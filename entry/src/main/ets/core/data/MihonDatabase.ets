import type { BackupTracking } from '../backup/BackupCodec';
import type { BookDownloadBatch } from '../domain/Models';
import relationalStore from '@ohos.data.relationalStore';
import url from '@ohos.url';
import util from '@ohos.util';
import { ValuesBucket } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import type { BusinessError } from '@kit.BasicServicesKit';
import { ChapterSummary, DownloadState, DownloadTask, LibraryCategory, MangaReaderSettings, MangaSortMeta, MangaBackupDetails, MangaSummary, READER_MODE_CHOICES, ReaderMode, ReaderModeChoice, PageDescriptor, ReadingHistoryItem, ReaderProgress, ReaderSettings, RestoreEntry, RestoreSession, RestoreSessionState, SourceMapping, UpdateItem, UpdateScheduleState } from '../domain/Models';
import { ChapterHistoryPosition, DownloadArchiveCommit, LibraryRepository, RemoteChapterMetadata, ReadDownloadProtection, MANGA_UPDATES_TRACKER_ID, ShelfFilter, ShelfFilters, localComicKey, localComicPagePath, isManagedDownloadPath, managedDownloadUri, matchingPageSnapshot, OFFLINE_DOWNLOAD_DAMAGED, readCleanupSnapshot } from '../library/LibraryRepository';
import { safeRdbCreateTransaction, safeRdbExec, safeTransactionExec, safeRdbInsert, safeRdbOpen, safeRdbQuery, safeRdbQueryByStep, safeRdbUpdate, safeResultClose, safeResultColumnIndex, safeResultDouble, safeResultFirstRow, safeResultIsNull, safeResultLong, safeResultNextRow, safeResultString } from '../platform/PlatformIo';
import { SourceCatalog, SourceCatalogEntry, SourceKind } from '../source/SourceCatalog';
import { planVerifiedManifest, VerifiedManifestBinding } from '../source/SourceManifestImporter';
import { ActiveLegadoRule, LegadoRuleStore, StoredLegadoSource } from '../source/LegadoRuleStore';
import { RuleRepositoryRecord } from '../source/RuleRepositoryModels';
import { DetectedRuleFormats, KazumiRuleIdentity, RuleRepositoryStore } from '../source/RuleRepositoryStore';
import { LegadoComicSource } from '../extension/LegadoRuleContracts';
import { ExtensionManifest } from '../extension/ExtensionContracts';

const DB_NAME: string = 'mihon.db';
const SCHEMA_VERSION: number = 42;
const PUBLISHER_FINGERPRINT: RegExp = /^[a-f0-9]{64}$/;

/**
 * Unread count is derived from chapters so it stays correct as the reader marks
 * chapters read, and it must agree with the chapter list the user actually sees.
 *
 * Upstream `libraryView.sq` anti-joins `excluded_scanlators` over its WHOLE
 * statistics subquery (`LEFT JOIN ... AND chapters.scanlator =
 * excluded_scanlators.scanlator ... WHERE excluded_scanlators.scanlator IS
 * NULL`), so a chapter belonging to a hidden scanlation group does not count as
 * unread. This is the same join, restricted to unread rows. The equality is
 * NULL-safe by construction: SQL's `NULL = anything` is unknown, so a chapter
 * with no scanlator never matches an exclusion row and is always counted —
 * see §112.2. `COUNT(*)` still returns 0 (not NULL) when a manga has no
 * chapters, so there is no need for a coalesce here.
 */
const MANGA_SELECT: string =
  'SELECT id, source_id, title, cover_uri, custom_cover_uri, favorite, backup_details_json, ' +
  '(SELECT COUNT(*) FROM chapter c ' +
  'LEFT JOIN excluded_scanlators es ON es.manga_id = c.manga_id AND es.scanlator = c.scanlator ' +
  'WHERE c.manga_id = manga.id AND c.is_read = 0 AND es.scanlator IS NULL) AS unread_count';
function addShelfFilter(conditions: string[], filter: ShelfFilter, expression: string): void {
  if (filter !== 'DISABLED') {
    conditions.push(filter === 'ENABLED_IS' ? expression : 'NOT (' + expression + ')');
  }
}

const VISIBLE_SHELF_CHAPTER = 'EXISTS (SELECT 1 FROM chapter c LEFT JOIN excluded_scanlators es ' +
  'ON es.manga_id = c.manga_id AND es.scanlator = c.scanlator ' +
  'WHERE c.manga_id = manga.id AND es.scanlator IS NULL AND ';
const CHAPTER_PAGES_SELECT: string =
  'SELECT page_index, url, headers_json, local_uri, rule_revision FROM page WHERE chapter_id = ? ORDER BY page_index ASC';
const CLEARABLE_MANGA_WHERE: string =
  "favorite = 0 AND source_id <> '' AND COALESCE(custom_cover_uri, '') = '' " +
  "AND CASE WHEN COALESCE(backup_details_json, '') = '' THEN 1 " +
  "WHEN json_valid(backup_details_json) = 0 THEN 0 " +
  "ELSE json_type(backup_details_json) = 'object' AND COALESCE(json_extract(backup_details_json, '$.notes'), '') = '' " +
  "AND COALESCE(json_type(backup_details_json, '$.tracking'), 'null') IN ('null', 'array') " +
  "AND COALESCE(json_array_length(backup_details_json, '$.tracking'), 0) = 0 END " +
  'AND id NOT IN (SELECT manga_id FROM chapter WHERE is_downloaded = 1 OR is_read = 1 OR bookmark = 1 OR backup_page_index > 0) ' +
  'AND id NOT IN (SELECT manga_id FROM reading_progress) ' +
  'AND id NOT IN (SELECT manga_id FROM reading_history) ' +
  'AND id NOT IN (SELECT manga_id FROM manga_category UNION ALL SELECT manga_id FROM manga_reader_settings ' +
  "UNION ALL SELECT manga_id FROM manga_chapter_prefs WHERE flags <> '0' " +
  'UNION ALL SELECT manga_id FROM excluded_scanlators ' +
  'UNION ALL SELECT manga_id FROM manga_sort_meta WHERE last_read > 0 OR fetch_interval < 0) ' +
  'AND id NOT IN (SELECT manga_id FROM download_task) ' +
  'AND id NOT IN (SELECT c.manga_id FROM chapter c JOIN page p ON p.chapter_id = c.id ' +
  "WHERE p.local_uri <> '') " +
  'AND id NOT IN (SELECT c.manga_id FROM chapter c JOIN pending_read_download_cleanup p ON p.chapter_id = c.id)';
const CLEARABLE_MANGA_COUNT: string = `SELECT COUNT(*) AS total FROM manga WHERE ${CLEARABLE_MANGA_WHERE}`;

function mangaUrlPath(id: string, sourceId: string): string | null {
  if (!sourceId || !id.startsWith(sourceId + ':')) return null;
  const remoteId = id.substring(sourceId.length + 1);
  if (!(remoteId.startsWith('/') || /^https?:\/\//i.test(remoteId)) || remoteId.includes('#')) return null;
  try {
    const parsed = url.URL.parseURL(remoteId, 'https://honya.invalid/');
    if (parsed.username || parsed.password) return null;
    return parsed.href.substring(parsed.origin.length);
  } catch (_) { return null; }
}

export class MihonDatabase {
  private store?: relationalStore.RdbStore;
  private opening?: Promise<void>;

  open(context: Context): Promise<void> {
    return this.opening ?? (this.store ? Promise.resolve() : this.reopen(context));
  }

  async recoverClosedStore(context: Context): Promise<void> {
    const store = this.getRdbStore();
    try {
      const result = await store.querySql('SELECT 1');
      safeResultClose(result);
    } catch (error) {
      if (Number((error as BusinessError).code) !== 14800014) {
        throw error instanceof Error ? error : new Error(String(error));
      }
      if (this.store === store) await this.reopen(context);
    }
  }

  private reopen(context: Context): Promise<void> {
    if (!this.opening) {
      this.opening = this.openStore(context).finally(() => { this.opening = undefined; });
    }
    return this.opening;
  }

  private async openStore(context: Context): Promise<void> {
    const config: relationalStore.StoreConfig = {
      name: DB_NAME,
      securityLevel: relationalStore.SecurityLevel.S3,
      encrypt: false
    };
    const store = await safeRdbOpen(context, config);
    await safeRdbExec(store, 'PRAGMA foreign_keys = ON');
    if (await this.schemaVersion(store) < SCHEMA_VERSION) {
      const transaction = await this.beginSchemaUpgrade(store);
      try {
        const version = await this.schemaVersion(transaction);
        if (version < SCHEMA_VERSION) {
          await this.migrate(version, transaction);
          await transaction.execute(`PRAGMA user_version = ${SCHEMA_VERSION}`);
        }
        await transaction.commit();
      } catch (error) {
        try { await transaction.rollback(); } catch (_) {}
        throw error instanceof Error ? error : new Error(String(error));
      }
    }
    this.store = store;
  }

  private async schemaVersion(connection: relationalStore.RdbStore | relationalStore.Transaction): Promise<number> {
    const result = await safeRdbQuery(connection, 'PRAGMA user_version');
    try {
      if (!safeResultFirstRow(result)) throw new Error('无法读取数据库版本');
      return safeResultLong(result, 0);
    } finally {
      safeResultClose(result);
    }
  }

  private async beginSchemaUpgrade(store: relationalStore.RdbStore): Promise<relationalStore.Transaction> {
    for (let attempt: number = 0; ; attempt++) {
      try {
        return await store.createTransaction({ transactionType: relationalStore.TransactionType.IMMEDIATE });
      } catch (error) {
        const code = Number((error as BusinessError).code);
        if (attempt >= 14 || (code !== 14800015 && code !== 14800024)) {
          throw error instanceof Error ? error : new Error(String(error));
        }
        await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 100); });
      }
    }
  }

  getRdbStore(): relationalStore.RdbStore {
    if (!this.store) throw new Error('MihonDatabase is not open');
    return this.store;
  }

  async findStoredMangaIds(sourceId: string, remoteIds: string[], urlPaths: string[]): Promise<Set<string>> {
    const stored = new Set<string>();
    const prefix = sourceId + ':';
    const find = async (column: string, keys: string[]): Promise<void> => {
      const batchSize = 200;
      for (let start = 0; start < keys.length; start += batchSize) {
        const batch = keys.slice(start, start + batchSize);
        const placeholders = batch.map((): string => '?').join(', ');
        const result = await safeRdbQueryByStep(this.getRdbStore(),
          `SELECT id FROM manga WHERE source_id = ? AND ${column} IN (${placeholders})`, [sourceId].concat(batch));
        try {
          while (safeResultNextRow(result)) stored.add(safeResultString(result, 0).substring(prefix.length));
        } finally { safeResultClose(result); }
      }
    };
    await find('id', remoteIds.map((remoteId: string): string => prefix + remoteId));
    await find('url_path_query', urlPaths);
    return stored;
  }

  async listStoredChapterRemoteIds(mangaId: string): Promise<string[]> {
    const prefix = mangaId + '#';
    const stored: string[] = [];
    const result = await safeRdbQueryByStep(this.getRdbStore(), 'SELECT id FROM chapter WHERE manga_id = ?', [mangaId]);
    try {
      while (safeResultNextRow(result)) {
        const id = safeResultString(result, 0);
        if (id.startsWith(prefix) && id.length > prefix.length) stored.push(id.substring(prefix.length));
      }
    } finally { safeResultClose(result); }
    return stored;
  }

  async localImportRecoveryReferences(mangaId: string, directory: string): Promise<Set<string> | undefined> {
    const key = localComicKey(mangaId);
    if (!key) throw new Error('本地漫画标识无效');
    const result = await safeRdbQuery(this.getRdbStore(), 'SELECT 1 FROM manga WHERE id = ?', [mangaId]);
    try {
      if (safeResultFirstRow(result)) return undefined;
    } finally { safeResultClose(result); }
    return this.listManagedFileReferences(directory, `${key}-`);
  }

  async listManagedFileReferences(directory: string, filePrefix: string = ''): Promise<Set<string>> {
    const prefix = `${directory}/${filePrefix}`;
    const result = await safeRdbQueryByStep(this.getRdbStore(),
      'SELECT uri FROM (SELECT cover_uri AS uri FROM manga UNION ALL SELECT custom_cover_uri FROM manga ' +
      'UNION ALL SELECT url FROM page UNION ALL SELECT local_uri FROM page) ' +
      'WHERE instr(uri, ?) = 1 OR instr(uri, ?) = 1', [prefix, `file://${prefix}`]);
    try {
      const paths = new Set<string>();
      let rows = 0;
      while (safeResultNextRow(result)) {
        const uri = safeResultString(result, 0);
        paths.add(uri.startsWith('file://') ? uri.substring(7) : uri);
        if (++rows % 512 === 0) {
          await new Promise<void>((resolve: () => void) => setTimeout(resolve, 0));
        }
      }
      return paths;
    } finally { safeResultClose(result); }
  }

  async isPublisherTrusted(fingerprint: string): Promise<boolean> {
    if (!PUBLISHER_FINGERPRINT.test(fingerprint)) return false;
    const result = await safeRdbQuery(this.getRdbStore(),
      'SELECT 1 FROM trusted_publisher WHERE fingerprint = ?', [fingerprint]);
    try {
      return safeResultFirstRow(result);
    } finally {
      safeResultClose(result);
    }
  }

  async trustPublisher(fingerprint: string): Promise<void> {
    if (!PUBLISHER_FINGERPRINT.test(fingerprint)) throw new Error('发布者公钥指纹无效');
    await safeRdbExec(this.getRdbStore(), 'INSERT OR IGNORE INTO trusted_publisher (fingerprint) VALUES (?)',
      [fingerprint]);
  }

  async revokePublisherTrust(fingerprint: string): Promise<void> {
    if (!PUBLISHER_FINGERPRINT.test(fingerprint)) throw new Error('发布者公钥指纹无效');
    await safeRdbExec(this.getRdbStore(), 'DELETE FROM trusted_publisher WHERE fingerprint = ?', [fingerprint]);
  }

  async listTrustedPublishers(): Promise<string[]> {
    const result = await safeRdbQuery(this.getRdbStore(), 'SELECT fingerprint FROM trusted_publisher ORDER BY fingerprint');
    const fingerprints: string[] = [];
    try {
      if (!safeResultFirstRow(result)) return fingerprints;
      do {
        fingerprints.push(safeResultString(result, 0));
      } while (safeResultNextRow(result));
    } finally {
      safeResultClose(result);
    }
    return fingerprints;
  }

  async registerVerifiedExtension(text: string, fingerprint: string, usedSavedTrust: boolean): Promise<boolean> {
    if (!PUBLISHER_FINGERPRINT.test(fingerprint)) throw new Error('发布者公钥指纹无效');
    const manifest = JSON.parse(text) as ExtensionManifest | null;
    if (!manifest || typeof manifest.extensionId !== 'string') throw new Error('extensionId 无效');
    const transaction: relationalStore.Transaction = await safeRdbCreateTransaction(this.getRdbStore());
    try {
      const owner = await transaction.querySql(
        'SELECT fingerprint, manifest_json, active FROM extension_publisher_binding WHERE extension_id = ?', [manifest.extensionId]);
      let binding: VerifiedManifestBinding | undefined;
      try {
        if (safeResultFirstRow(owner)) {
          binding = { fingerprint: safeResultString(owner, 0), manifestText: safeResultString(owner, 1), inactive: safeResultLong(owner, 2) === 0 };
        }
      } finally {
        safeResultClose(owner);
      }
      if (usedSavedTrust || binding !== undefined) {
        const trusted = await transaction.querySql('SELECT 1 FROM trusted_publisher WHERE fingerprint = ?', [fingerprint]);
        try {
          if (!safeResultFirstRow(trusted)) throw new Error('请先在本机信任此发布者');
        } finally {
          safeResultClose(trusted);
        }
      }
      const existing = readSourceCatalog(await transaction.querySql(
        'SELECT source_id, extension_id, name, lang, kind, version, enabled, capabilities_json, icon_url FROM source_catalog'));
      const plan = planVerifiedManifest(text, fingerprint, existing, binding);
      for (const source of plan.sources) {
        const metadata: ValuesBucket = {
          name: source.name, lang: source.lang, version: source.version,
          capabilities_json: JSON.stringify(source.capabilities), updated_at: Date.now()
        };
        if (plan.updated) {
          const where = new relationalStore.RdbPredicates('source_catalog');
          where.equalTo('source_id', source.sourceId).equalTo('extension_id', source.extensionId).equalTo('kind', 'native');
          if (binding?.inactive) metadata.enabled = 0;
          if (await transaction.update(metadata, where) !== 1) throw new Error('更新来源失败');
        } else {
          const rule = await transaction.querySql('SELECT 1 FROM source_rule WHERE source_id = ?', [source.sourceId]);
          try {
            if (safeResultFirstRow(rule)) throw new Error('签名包中的来源 ID 已被规则书源占用');
          } finally {
            safeResultClose(rule);
          }
          metadata.source_id = source.sourceId;
          metadata.extension_id = source.extensionId;
          metadata.kind = source.kind;
          metadata.enabled = 0;
          if (await transaction.insert('source_catalog', metadata) < 0) throw new Error('登记来源失败');
        }
      }
      if (plan.updated) {
        const where = new relationalStore.RdbPredicates('extension_publisher_binding');
        where.equalTo('extension_id', manifest.extensionId);
        if (await transaction.update({ manifest_json: text, active: 1 }, where) !== 1) throw new Error('更新扩展记录失败');
      } else {
        const ownerId = await transaction.insert('extension_publisher_binding', {
          extension_id: manifest.extensionId, fingerprint, manifest_json: text
        });
        if (ownerId < 0) throw new Error('登记发布者绑定失败');
      }
      await transaction.commit();
      return plan.updated;
    } catch (error) {
      try { await transaction.rollback(); } catch (_) { /* The SDK may have closed the transaction. */ }
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  async listRegisteredExtensionManifests(): Promise<ExtensionManifest[]> {
    const result = await safeRdbQuery(this.getRdbStore(),
      'SELECT manifest_json FROM extension_publisher_binding WHERE active = 1 ORDER BY extension_id');
    const manifests: ExtensionManifest[] = [];
    try {
      if (!safeResultFirstRow(result)) return manifests;
      do {
        manifests.push(JSON.parse(safeResultString(result, 0)) as ExtensionManifest);
      } while (safeResultNextRow(result));
      return manifests;
    } finally {
      safeResultClose(result);
    }
  }

  async listRegisteredExtensions(): Promise<string[]> {
    const result = await safeRdbQuery(this.getRdbStore(),
      'SELECT extension_id FROM extension_publisher_binding WHERE active = 1 ORDER BY extension_id');
    const ids: string[] = [];
    try {
      if (!safeResultFirstRow(result)) return ids;
      do {
        ids.push(safeResultString(result, 0));
      } while (safeResultNextRow(result));
    } finally {
      safeResultClose(result);
    }
    return ids;
  }

  async removeRegisteredExtension(extensionId: string): Promise<void> {
    const transaction = await safeRdbCreateTransaction(this.getRdbStore());
    try {
      const binding = new relationalStore.RdbPredicates('extension_publisher_binding')
        .equalTo('extension_id', extensionId).equalTo('active', 1);
      if (await transaction.update({ active: 0 }, binding) !== 1) throw new Error('该扩展未登记');
      const sources = new relationalStore.RdbPredicates('source_catalog')
        .equalTo('extension_id', extensionId).equalTo('kind', 'native');
      await transaction.update({ enabled: 0 }, sources);
      await transaction.commit();
    } catch (error) {
      try { await transaction.rollback(); } catch (_) { /* The SDK may have closed the transaction. */ }
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  private async migrate(version: number, transaction: relationalStore.Transaction): Promise<void> {
    if (version < 1) {
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS manga (
          id TEXT PRIMARY KEY NOT NULL,
          source_id TEXT NOT NULL,
          title TEXT NOT NULL,
          cover_uri TEXT,
          favorite INTEGER NOT NULL DEFAULT 0,
          unread_count INTEGER NOT NULL DEFAULT 0,
          updated_at INTEGER NOT NULL
        )
      `);
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS reading_progress (
          manga_id TEXT PRIMARY KEY NOT NULL,
          chapter_id TEXT NOT NULL,
          page_index INTEGER NOT NULL DEFAULT 0,
          scroll_ratio REAL NOT NULL DEFAULT 0,
          updated_at INTEGER NOT NULL,
          FOREIGN KEY(manga_id) REFERENCES manga(id) ON DELETE CASCADE
        )
      `);
    }
    if (version < 2) {
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS chapter (
          id TEXT PRIMARY KEY NOT NULL,
          manga_id TEXT NOT NULL,
          name TEXT NOT NULL,
          chapter_number REAL NOT NULL,
          is_read INTEGER NOT NULL DEFAULT 0,
          is_downloaded INTEGER NOT NULL DEFAULT 0,
          page_count INTEGER NOT NULL DEFAULT 0,
          updated_at INTEGER NOT NULL,
          FOREIGN KEY(manga_id) REFERENCES manga(id) ON DELETE CASCADE
        )
      `);
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS page (
          id TEXT PRIMARY KEY NOT NULL,
          chapter_id TEXT NOT NULL,
          page_index INTEGER NOT NULL,
          url TEXT NOT NULL,
          headers_json TEXT,
          FOREIGN KEY(chapter_id) REFERENCES chapter(id) ON DELETE CASCADE,
          UNIQUE(chapter_id, page_index)
        )
      `);
    }
    if (version < 3) {
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS reading_history (
          id TEXT PRIMARY KEY NOT NULL,
          manga_id TEXT NOT NULL,
          chapter_id TEXT NOT NULL,
          page_index INTEGER NOT NULL DEFAULT 0,
          read_at INTEGER NOT NULL,
          FOREIGN KEY(manga_id) REFERENCES manga(id) ON DELETE CASCADE,
          FOREIGN KEY(chapter_id) REFERENCES chapter(id) ON DELETE CASCADE
        )
      `);
      await safeTransactionExec(transaction, 'CREATE INDEX IF NOT EXISTS idx_history_read_at ON reading_history(read_at DESC)');
    }
    if (version < 4) {
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS source_catalog (
          source_id TEXT PRIMARY KEY NOT NULL,
          extension_id TEXT NOT NULL,
          name TEXT NOT NULL,
          lang TEXT NOT NULL,
          kind TEXT NOT NULL,
          version TEXT NOT NULL,
          enabled INTEGER NOT NULL DEFAULT 1,
          capabilities_json TEXT NOT NULL DEFAULT '[]',
          updated_at INTEGER NOT NULL
        )
      `);
    }
    if (version < 5) {
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS reader_settings (
          id INTEGER PRIMARY KEY NOT NULL,
          mode TEXT NOT NULL DEFAULT '单页',
          rtl INTEGER NOT NULL DEFAULT 0,
          auto_hide_controls INTEGER NOT NULL DEFAULT 0,
          updated_at INTEGER NOT NULL
        )
      `);
      await safeTransactionExec(transaction, 'INSERT OR IGNORE INTO reader_settings (id, mode, rtl, auto_hide_controls, updated_at) VALUES (1, ?, ?, ?, ?)', ['单页', 1, 0, Date.now()]);
    }
    if (version < 6) {
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS download_task (
          id TEXT PRIMARY KEY NOT NULL, manga_id TEXT NOT NULL, chapter_id TEXT NOT NULL,
          manga_title TEXT NOT NULL, chapter_name TEXT NOT NULL, state TEXT NOT NULL,
          completed_pages INTEGER NOT NULL DEFAULT 0, total_pages INTEGER NOT NULL DEFAULT 0,
          error TEXT, updated_at INTEGER NOT NULL,
          FOREIGN KEY(manga_id) REFERENCES manga(id) ON DELETE CASCADE,
          FOREIGN KEY(chapter_id) REFERENCES chapter(id) ON DELETE CASCADE
        )
      `);
    }
    if (version < 7 && !await this.columnExists(transaction, 'page', 'local_uri')) {
      await safeTransactionExec(transaction, 'ALTER TABLE page ADD COLUMN local_uri TEXT');
    }
    if (version < 8) {
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS source_rule (
          source_id TEXT PRIMARY KEY NOT NULL,
          name TEXT NOT NULL,
          base_url TEXT NOT NULL,
          rules_json TEXT NOT NULL,
          uses_script INTEGER NOT NULL DEFAULT 0,
          updated_at INTEGER NOT NULL
        )
      `);
    }
    if (version < 9) {
      // Bookshelf categories restored from Mihon backups. backup_order/flags are
      // TEXT because the upstream Kotlin fields are Long (decimal strings, may
      // exceed Number.MAX_SAFE_INTEGER). sort_order is a small local display index.
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS category (
          id TEXT PRIMARY KEY NOT NULL,
          name TEXT NOT NULL,
          sort_order INTEGER NOT NULL DEFAULT 0,
          backup_order TEXT NOT NULL DEFAULT '0',
          flags TEXT NOT NULL DEFAULT '0',
          updated_at INTEGER NOT NULL
        )
      `);
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS manga_category (
          manga_id TEXT NOT NULL,
          category_id TEXT NOT NULL,
          PRIMARY KEY (manga_id, category_id),
          FOREIGN KEY(manga_id) REFERENCES manga(id) ON DELETE CASCADE,
          FOREIGN KEY(category_id) REFERENCES category(id) ON DELETE CASCADE
        )
      `);
      await safeTransactionExec(transaction, 'CREATE INDEX IF NOT EXISTS idx_manga_category_cat ON manga_category(category_id)');
    }
    if (version < 10) {
      // Backup-import journal (design §10.2 分批事务写入 + 失败恢复/断点续传).
      // restore_session.id is the backup file's SHA-256 so re-picking the same
      // file resumes the same session. restore_entry records per-manga outcome
      // so a killed import skips work that already committed.
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS restore_session (
          id TEXT PRIMARY KEY NOT NULL,
          file_name TEXT NOT NULL,
          staged_path TEXT NOT NULL DEFAULT '',
          total_manga INTEGER NOT NULL DEFAULT 0,
          done_manga INTEGER NOT NULL DEFAULT 0,
          failed_manga INTEGER NOT NULL DEFAULT 0,
          state TEXT NOT NULL DEFAULT 'running',
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL
        )
      `);
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS restore_entry (
          session_id TEXT NOT NULL,
          manga_id TEXT NOT NULL,
          ok INTEGER NOT NULL DEFAULT 0,
          message TEXT NOT NULL DEFAULT '',
          PRIMARY KEY (session_id, manga_id),
          FOREIGN KEY(session_id) REFERENCES restore_session(id) ON DELETE CASCADE
        )
      `);
    }
    if (version < 11) {
      // Manual mapping of an offline source to a local one (design §10.2 step 5).
      // Manga ids keep the backup's original source id so chapters/pages/progress
      // stay attached; lookups translate through this table instead.
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS source_mapping (
          original_source_id TEXT PRIMARY KEY NOT NULL,
          declared_name TEXT NOT NULL DEFAULT '',
          mapped_source_id TEXT NOT NULL DEFAULT '',
          mapped_name TEXT NOT NULL DEFAULT '',
          updated_at INTEGER NOT NULL
        )
      `);
    }
    if (version < 12) {
      // Library-sort metadata lives in its own table: `saveManga` rebuilds a
      // whole ValuesBucket on every update, so storing these columns on `manga`
      // would let an ordinary re-save wipe backup-imported values. All columns
      // are nullable and mean "unknown", matching upstream libraryView.sq's
      // coalesce(..., 0) — we never fabricate a date that was not imported.
      // No FK to manga: browsing a source creates manga rows lazily, and the
      // metadata must survive a manga row being re-created.
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS manga_sort_meta (
          manga_id TEXT PRIMARY KEY NOT NULL,
          date_added INTEGER,
          last_read INTEGER,
          latest_upload INTEGER,
          chapter_fetched_at INTEGER,
          total_chapters INTEGER
        )
      `);
    }
    if (version < 13) {
      // Singleton row for the OPTIONAL foreground library-update check (design
      // §9). Kept as its own table (like reader_settings) rather than a generic
      // KV: default is disabled, so a missing row must never enable network
      // access. `last_check_at` is the last SUCCESSFUL foreground check only —
      // a failed run leaves it untouched so the next foreground retries.
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS update_schedule (
          id INTEGER PRIMARY KEY NOT NULL,
          enabled INTEGER NOT NULL DEFAULT 0,
          last_check_at INTEGER NOT NULL DEFAULT 0,
          interval_ms INTEGER NOT NULL DEFAULT 0,
          last_result TEXT NOT NULL DEFAULT '',
          updated_at INTEGER NOT NULL DEFAULT 0
        )
      `);
      await safeTransactionExec(transaction, 'INSERT OR IGNORE INTO update_schedule (id, enabled, last_check_at, interval_ms, last_result, updated_at) VALUES (1, 0, 0, 0, \'\', 0)');
    }
    if (version < 14) {
      if (!await this.columnExists(transaction, 'chapter', 'date_fetch')) {
        await safeTransactionExec(transaction, 'ALTER TABLE chapter ADD COLUMN date_fetch TEXT');
      }
      if (!await this.columnExists(transaction, 'chapter', 'date_upload')) {
        await safeTransactionExec(transaction, 'ALTER TABLE chapter ADD COLUMN date_upload TEXT');
      }
    }
    if (version < 15 && !await this.columnExists(transaction, 'chapter', 'bookmark')) {
      await safeTransactionExec(transaction, 'ALTER TABLE chapter ADD COLUMN bookmark INTEGER NOT NULL DEFAULT 0');
    }
    if (version < 16) {
      await safeTransactionExec(transaction, `CREATE TABLE IF NOT EXISTS trusted_publisher (fingerprint TEXT PRIMARY KEY NOT NULL)`);
    }
    if (version < 17) {
      await safeTransactionExec(transaction, `CREATE TABLE IF NOT EXISTS extension_publisher_binding (
        extension_id TEXT COLLATE NOCASE PRIMARY KEY NOT NULL,
        fingerprint TEXT NOT NULL,
        manifest_json TEXT NOT NULL
      )`);
      await safeTransactionExec(transaction, `CREATE TRIGGER IF NOT EXISTS protect_bound_source_insert
        BEFORE INSERT ON source_catalog
        WHEN EXISTS (
          SELECT 1 FROM extension_publisher_binding
          WHERE extension_id = NEW.extension_id OR extension_id = (
            SELECT extension_id FROM source_catalog WHERE source_id = NEW.source_id
          )
        )
        BEGIN SELECT RAISE(ABORT, 'Source ID belongs to a verified extension'); END`);
      await safeTransactionExec(transaction, `CREATE TRIGGER IF NOT EXISTS protect_bound_source_rule_insert
        BEFORE INSERT ON source_rule
        WHEN EXISTS (
          SELECT 1 FROM source_catalog AS source
          JOIN extension_publisher_binding AS binding ON binding.extension_id = source.extension_id
          WHERE source.source_id = NEW.source_id
        )
        BEGIN SELECT RAISE(ABORT, 'Source ID belongs to a verified extension'); END`);
    }
    if (version < 18) {
      // MANGA_SELECT derives unread_count with a correlated subquery
      // `COUNT(*) FROM chapter WHERE manga_id = manga.id AND is_read = 0`.
      // Without a covering index SQLite scans the whole chapter table once per
      // manga row. Measured on a 1002-manga / 200005-chapter database: 1122 ms
      // without this index, 11 ms with it (~100x). The query stays correct
      // either way — this is purely the plan, so it is safe to add on upgrade.
      await safeTransactionExec(transaction, 'CREATE INDEX IF NOT EXISTS idx_chapter_manga_read ON chapter(manga_id, is_read)');
    }
    if (version < 19) {
      // `last_update` mirrors upstream `manga.lastUpdate`: the last time this
      // device saw the chapter list change (see MangaSortMeta.lastUpdate for the
      // verified upstream call chain). It is NOT the source's server time and it
      // is NOT `manga.updated_at` (a row-write timestamp bumped by every save,
      // including backup merges and cover edits). Kept nullable: unknown until a
      // chapter sync actually happens, exactly like upstream on a fresh install.
      //
      // ADD COLUMN is the only non-idempotent migration here (`CREATE TABLE IF
      // NOT EXISTS` and `CREATE INDEX IF NOT EXISTS` tolerate a replay). SQLite
      // has no `ADD COLUMN IF NOT EXISTS`, and this statement is followed by a
      // separate `PRAGMA user_version` write — if the process dies in between,
      // every later launch would replay the ALTER, hit "duplicate column name",
      // and be unable to open the database again. Probe PRAGMA table_info first.
      const hasColumn: boolean = await this.columnExists(transaction, 'manga_sort_meta', 'last_update');
      if (!hasColumn) {
        await safeTransactionExec(transaction, 'ALTER TABLE manga_sort_meta ADD COLUMN last_update INTEGER');
      }
    }
    if (version < 20) {
      // Two things at once:
      //
      // 1. `chapter.source_order` — the source's own listing ordinal, mirroring
      //    upstream `SyncChaptersWithSource: .copy(sourceOrder = i.toLong())`.
      //    Without it "来源顺序" sorting has nothing to sort on. Nullable, and
      //    rows written before this column stay NULL so the list can say
      //    "本机尚未记录来源顺序" instead of silently treating them as 0.
      //
      // 2. `manga_chapter_prefs` — per-manga chapterFlags, kept in its own table
      //    because `manga` rows are rewritten wholesale by `saveManga` on every
      //    browse/update/backup-merge, which would wipe a column added there.
      //    Same reasoning as `manga_sort_meta`.
      //
      // Both statements must be replay-safe: SQLite has no `ADD COLUMN IF NOT
      // EXISTS`, and a kill between the ALTER and the version bump would
      // otherwise make the database permanently unopenable.
      const hasSourceOrder: boolean = await this.columnExists(transaction, 'chapter', 'source_order');
      if (!hasSourceOrder) {
        await safeTransactionExec(transaction, 'ALTER TABLE chapter ADD COLUMN source_order INTEGER');
      }
      // No DEFAULT on `flags`: every write supplies it, and an escaped quote in
      // the DDL breaks the schema-extraction regex the harness suites use.
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS manga_chapter_prefs (
          manga_id TEXT PRIMARY KEY NOT NULL,
          flags TEXT NOT NULL,
          updated_at INTEGER NOT NULL
        )
      `);
    }

    if (version < 21) {
      // Two things at once, both about scanlation groups:
      //
      // 1. `chapter.scanlator` — the group that published the chapter, mirroring
      //    upstream `Chapter.scanlator: String?` / the `chapters.scanlator` column.
      //    The adapter layer already parsed it (`SourceChapter.scanlator`) and the
      //    reader was already rendering it, but nothing ever wrote it down, so the
      //    filter below would have had no data to work on. Nullable: a source that
      //    does not attribute chapters leaves it NULL, and upstream's SQL joins on
      //    equality, so a NULL scanlator never matches an exclusion row.
      //
      // 2. `excluded_scanlators` — upstream's own table
      //    (`excluded_scanlators.sq`): one row per manga+group the user has hidden.
      //    Keyed by (manga_id, scanlator) with FK to manga, so removing a manga
      //    takes its exclusions with it instead of orphaning them.
      //
      // Both statements must be replay-safe: SQLite has no `ADD COLUMN IF NOT
      // EXISTS`, and a kill between the ALTER and the version bump would otherwise
      // make the database permanently unopenable.
      const hasScanlator: boolean = await this.columnExists(transaction, 'chapter', 'scanlator');
      if (!hasScanlator) {
        await safeTransactionExec(transaction, 'ALTER TABLE chapter ADD COLUMN scanlator TEXT');
      }
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS excluded_scanlators (
          manga_id TEXT NOT NULL,
          scanlator TEXT NOT NULL,
          PRIMARY KEY (manga_id, scanlator),
          FOREIGN KEY (manga_id) REFERENCES manga (id) ON DELETE CASCADE
        )
      `);
    }
    if (version < 22) {
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS manga_reader_settings (
          manga_id TEXT PRIMARY KEY NOT NULL,
          mode TEXT NOT NULL,
          rtl INTEGER NOT NULL,
          FOREIGN KEY(manga_id) REFERENCES manga(id) ON DELETE CASCADE
        )
      `);
    }
    if (version < 23) {
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS local_comic_fingerprint (
          fingerprint TEXT PRIMARY KEY NOT NULL,
          manga_id TEXT UNIQUE NOT NULL,
          FOREIGN KEY(manga_id) REFERENCES manga(id) ON DELETE CASCADE
        )
      `);
    }
    if (version < 24) {
      if (!await this.columnExists(transaction, 'manga', 'backup_details_json')) {
        await safeTransactionExec(transaction, 'ALTER TABLE manga ADD COLUMN backup_details_json TEXT');
      }
    }
    if (version < 25) {
      if (!await this.columnExists(transaction, 'extension_publisher_binding', 'active')) {
        await safeTransactionExec(transaction, 'ALTER TABLE extension_publisher_binding ADD COLUMN active INTEGER NOT NULL DEFAULT 1');
      }
    }
    if (version < 26) {
      if (!await this.columnExists(transaction, 'manga_sort_meta', 'fetch_interval')) {
        await safeTransactionExec(transaction, 'ALTER TABLE manga_sort_meta ADD COLUMN fetch_interval INTEGER');
      }
      if (!await this.columnExists(transaction, 'manga_sort_meta', 'next_update_at')) {
        await safeTransactionExec(transaction, 'ALTER TABLE manga_sort_meta ADD COLUMN next_update_at INTEGER');
      }
    }
    if (version < 27) {
      if (!await this.columnExists(transaction, 'update_schedule', 'skip_outside_release_period')) {
        await safeTransactionExec(transaction, 'ALTER TABLE update_schedule ADD COLUMN skip_outside_release_period INTEGER NOT NULL DEFAULT 1');
      }
    }
    if (version < 28) {
      if (!await this.columnExists(transaction, 'manga', 'custom_cover_uri')) {
        await safeTransactionExec(transaction, 'ALTER TABLE manga ADD COLUMN custom_cover_uri TEXT');
      }
    }
    if (version < 29) {
      if (!await this.columnExists(transaction, 'download_task', 'queue_position')) {
        await safeTransactionExec(transaction, 'ALTER TABLE download_task ADD COLUMN queue_position INTEGER');
      }
    }
    if (version < 30) {
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS pending_read_download_cleanup (
          chapter_id TEXT PRIMARY KEY NOT NULL,
          retired_json TEXT NOT NULL DEFAULT '[]',
          FOREIGN KEY(chapter_id) REFERENCES chapter(id) ON DELETE CASCADE
        )
      `);
    }
    if (version < 31) {
      if (!await this.columnExists(transaction, 'pending_read_download_cleanup', 'offset_slots')) {
        await safeTransactionExec(transaction, 'ALTER TABLE pending_read_download_cleanup ADD COLUMN offset_slots INTEGER');
      }
      if (!await this.columnExists(transaction, 'pending_read_download_cleanup', 'snapshot_json')) {
        await safeTransactionExec(transaction, 'ALTER TABLE pending_read_download_cleanup ADD COLUMN snapshot_json TEXT');
      }
    }
    if (version < 32) {
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS rule_repository (
          url TEXT PRIMARY KEY NOT NULL,
          name TEXT NOT NULL,
          enabled INTEGER NOT NULL DEFAULT 1,
          last_synced_at INTEGER NOT NULL DEFAULT 0,
          last_error TEXT,
          cached_index_json TEXT
        )
      `);
      if (!await this.columnExists(transaction, 'source_rule', 'repo_url')) {
        await safeTransactionExec(transaction, 'ALTER TABLE source_rule ADD COLUMN repo_url TEXT');
      }
      if (!await this.columnExists(transaction, 'source_rule', 'remote_rule_id')) {
        await safeTransactionExec(transaction, 'ALTER TABLE source_rule ADD COLUMN remote_rule_id TEXT');
      }
      if (!await this.columnExists(transaction, 'source_rule', 'version')) {
        await safeTransactionExec(transaction, 'ALTER TABLE source_rule ADD COLUMN version TEXT');
      }
      if (!await this.columnExists(transaction, 'source_rule', 'version_code')) {
        await safeTransactionExec(transaction, 'ALTER TABLE source_rule ADD COLUMN version_code INTEGER');
      }
      if (!await this.columnExists(transaction, 'source_rule', 'schema_type')) {
        await safeTransactionExec(transaction, 'ALTER TABLE source_rule ADD COLUMN schema_type TEXT');
      }
    }
    if (version < 33) {
      await safeTransactionExec(transaction,
        "DELETE FROM source_catalog WHERE extension_id IN ('demo-keiyoushi', 'native-manwayuplus')");
    }
    if (version < 34) {
      if (!await this.columnExists(transaction, 'source_catalog', 'icon_url')) {
        await safeTransactionExec(transaction, 'ALTER TABLE source_catalog ADD COLUMN icon_url TEXT');
      }
    }
    if (version < 35) {
      await safeTransactionExec(transaction, `
        CREATE TRIGGER IF NOT EXISTS manga_favorite_date_insert
        AFTER INSERT ON manga WHEN NEW.favorite = 1
        BEGIN
          INSERT INTO manga_sort_meta (manga_id, date_added) VALUES (NEW.id, NEW.updated_at)
          ON CONFLICT(manga_id) DO UPDATE SET date_added = excluded.date_added
          WHERE COALESCE(manga_sort_meta.date_added, 0) <= 0;
        END
      `);
      await safeTransactionExec(transaction, `
        CREATE TRIGGER IF NOT EXISTS manga_favorite_date_update
        AFTER UPDATE OF favorite ON manga WHEN OLD.favorite != NEW.favorite
        BEGIN
          INSERT INTO manga_sort_meta (manga_id, date_added)
          VALUES (NEW.id, CASE WHEN NEW.favorite = 1 THEN NEW.updated_at ELSE NULL END)
          ON CONFLICT(manga_id) DO UPDATE SET date_added = excluded.date_added;
        END
      `);
    }
    if (version < 36) {
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS book_download_batch (
          manga_id TEXT NOT NULL,
          chapter_id TEXT NOT NULL,
          PRIMARY KEY(manga_id, chapter_id),
          FOREIGN KEY(manga_id) REFERENCES manga(id) ON DELETE CASCADE,
          FOREIGN KEY(chapter_id) REFERENCES chapter(id) ON DELETE CASCADE
        )
      `);
    }
    if (version < 37 && !await this.columnExists(transaction, 'chapter', 'backup_page_index')) {
      await safeTransactionExec(transaction, 'ALTER TABLE chapter ADD COLUMN backup_page_index INTEGER');
    }
    if (version < 38) {
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS kazumi_rule_identity (
          repo_url TEXT NOT NULL,
          rule_id TEXT NOT NULL,
          lang TEXT NOT NULL,
          base_url TEXT NOT NULL,
          source_id TEXT NOT NULL,
          PRIMARY KEY (repo_url, rule_id)
        )
      `);
      await safeTransactionExec(transaction, `
        INSERT OR IGNORE INTO kazumi_rule_identity (repo_url, rule_id, lang, base_url, source_id)
        SELECT r.repo_url, r.remote_rule_id, c.lang, r.base_url, r.source_id
        FROM source_rule r JOIN source_catalog c ON r.source_id = c.source_id
        WHERE r.schema_type = 'kazumi-comic-v1' AND r.repo_url <> '' AND r.remote_rule_id <> ''
      `);
    }
    if (version < 39) {
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS repo_rule_former_origin (
          source_id TEXT NOT NULL,
          origin TEXT NOT NULL,
          PRIMARY KEY (source_id, origin)
        )
      `);
    }
    if (version < 40) {
      if (!(await this.columnExists(transaction, 'manga', 'url_path_query'))) {
        await safeTransactionExec(transaction, 'ALTER TABLE manga ADD COLUMN url_path_query TEXT');
      }
      await this.backfillMangaUrlPaths(transaction);
      await safeTransactionExec(transaction, 'CREATE INDEX IF NOT EXISTS idx_manga_url_path ON manga (source_id, url_path_query) ' +
        'WHERE url_path_query IS NOT NULL');
    }
    if (version < 41) {
      await safeTransactionExec(transaction, `
        CREATE TABLE IF NOT EXISTS repo_rule_detected_formats (
          repo_url TEXT NOT NULL REFERENCES rule_repository(url) ON DELETE CASCADE,
          rule_id TEXT NOT NULL,
          payload_key TEXT NOT NULL,
          content_format TEXT,
          image_format TEXT,
          PRIMARY KEY (repo_url, rule_id)
        )
      `);
    }
    if (version < 42) {
      if (!(await this.columnExists(transaction, 'source_rule', 'revision'))) {
        await safeTransactionExec(transaction, "ALTER TABLE source_rule ADD COLUMN revision TEXT NOT NULL DEFAULT ''");
      }
      if (!(await this.columnExists(transaction, 'page', 'rule_revision'))) {
        await safeTransactionExec(transaction, 'ALTER TABLE page ADD COLUMN rule_revision TEXT');
      }
      await safeTransactionExec(transaction, "UPDATE source_rule SET revision = lower(hex(randomblob(16))) WHERE revision = ''");
    }
  }

  private async backfillMangaUrlPaths(transaction: relationalStore.Transaction): Promise<void> {
    let cursor = '';
    for (;;) {
      const start = cursor;
      const paths = new Map<string, string>();
      const result = await safeRdbQuery(transaction,
        "SELECT id, source_id FROM manga WHERE id > ? AND source_id <> '' ORDER BY id LIMIT 200", [start]);
      try {
        while (safeResultNextRow(result)) {
          cursor = safeResultString(result, 0);
          const path = mangaUrlPath(cursor, safeResultString(result, 1));
          if (path !== null) paths.set(cursor, path);
        }
      } finally { safeResultClose(result); }
      if (cursor === start) return;
      for (const entry of paths.entries()) {
        await safeTransactionExec(transaction, 'UPDATE manga SET url_path_query = ? WHERE id = ?', [entry[1], entry[0]]);
      }
    }
  }

  /**
   * True when `table.column` already exists. Used to make ALTER-TABLE
   * migrations replay-safe: a kill between the ALTER and the
   * `PRAGMA user_version` bump must not make the database permanently
   * unopenable with "duplicate column name".
   */
  private async columnExists(store: relationalStore.RdbStore | relationalStore.Transaction, table: string,
    column: string): Promise<boolean> {
    const result: relationalStore.ResultSet = await safeRdbQuery(store, `PRAGMA table_info(${table})`);
    try {
      let found: boolean = false;
      const nameIndex: number = safeResultColumnIndex(result, 'name');
      if (safeResultFirstRow(result)) {
        do {
          if (!safeResultIsNull(result, nameIndex) && safeResultString(result, nameIndex) === column) {
            found = true;
            break;
          }
        } while (safeResultNextRow(result));
      }
      return found;
    } finally {
      safeResultClose(result);
    }
  }
}

function valueAsString(result: relationalStore.ResultSet, column: string): string {
  return safeResultString(result, safeResultColumnIndex(result, column));
}

function valueAsNumber(result: relationalStore.ResultSet, column: string): number {
  return safeResultLong(result, safeResultColumnIndex(result, column));
}

function readSourceCatalog(result: relationalStore.ResultSet): SourceCatalogEntry[] {
  try {
    const rows: SourceCatalogEntry[] = [];
    if (!safeResultFirstRow(result)) return rows;
    do {
      const iconUrl = valueAsOptionalString(result, 'icon_url');
      if (iconUrl && iconUrl.length > 0) {
        rows.push({
          sourceId: valueAsString(result, 'source_id'),
          extensionId: valueAsString(result, 'extension_id'),
          name: valueAsString(result, 'name'),
          lang: valueAsString(result, 'lang'),
          kind: valueAsString(result, 'kind') as SourceKind,
          version: valueAsString(result, 'version'),
          enabled: valueAsNumber(result, 'enabled') !== 0,
          capabilities: JSON.parse(valueAsString(result, 'capabilities_json')) as string[],
          iconUrl
        });
      } else {
        rows.push({
          sourceId: valueAsString(result, 'source_id'),
          extensionId: valueAsString(result, 'extension_id'),
          name: valueAsString(result, 'name'),
          lang: valueAsString(result, 'lang'),
          kind: valueAsString(result, 'kind') as SourceKind,
          version: valueAsString(result, 'version'),
          enabled: valueAsNumber(result, 'enabled') !== 0,
          capabilities: JSON.parse(valueAsString(result, 'capabilities_json')) as string[]
        });
      }
    } while (safeResultNextRow(result));
    return rows;
  } finally {
    safeResultClose(result);
  }
}

function valueAsOptionalString(result: relationalStore.ResultSet, column: string): string | undefined {
  const index: number = safeResultColumnIndex(result, column);
  return safeResultIsNull(result, index) ? undefined : safeResultString(result, index);
}

function valueAsOptionalNumber(result: relationalStore.ResultSet, column: string): number | undefined {
  const index: number = safeResultColumnIndex(result, column);
  return safeResultIsNull(result, index) ? undefined : safeResultLong(result, index);
}

function readChapterPages(result: relationalStore.ResultSet): PageDescriptor[] {
  try {
    const rows: PageDescriptor[] = [];
    if (!safeResultFirstRow(result)) return rows;
    do {
      const headers: string | undefined = valueAsOptionalString(result, 'headers_json');
      rows.push({
        index: valueAsNumber(result, 'page_index'),
        url: valueAsString(result, 'url'),
        headers: headers ? JSON.parse(headers) as Record<string, string> : undefined,
        localUri: valueAsOptionalString(result, 'local_uri'),
        ruleRevision: valueAsOptionalString(result, 'rule_revision')
      });
    } while (safeResultNextRow(result));
    return rows;
  } finally {
    safeResultClose(result);
  }
}

function chapterPageValues(chapterId: string, page: PageDescriptor): ValuesBucket {
  return {
    id: `${chapterId}-${page.index}`,
    chapter_id: chapterId,
    page_index: page.index,
    url: page.url,
    headers_json: page.headers ? JSON.stringify(page.headers) : null,
    local_uri: page.localUri ?? null,
    rule_revision: page.ruleRevision ?? null
  };
}

export class ArkDataLibraryRepository implements LibraryRepository {
  private readonly database: MihonDatabase;
  private readonly readTransaction?: relationalStore.Transaction;
  private readonly writeTransaction?: relationalStore.Transaction;
  private writeQueue: Promise<void> = Promise.resolve();

  constructor(database: MihonDatabase, readTransaction?: relationalStore.Transaction,
    writeTransaction?: relationalStore.Transaction) {
    this.database = database;
    this.readTransaction = readTransaction;
    this.writeTransaction = writeTransaction;
  }

  runInTransaction<T>(work: (repository: LibraryRepository) => Promise<T>): Promise<T> {
    return this.withWriteTransaction((transaction: relationalStore.Transaction) =>
      work(new ArkDataLibraryRepository(this.database, undefined, transaction)));
  }

  private withWriteTransaction<T>(work: (transaction: relationalStore.Transaction) => Promise<T>): Promise<T> {
    if (this.writeTransaction) return work(this.writeTransaction);
    return this.queueWrite(async (): Promise<T> => {
      const transaction = await safeRdbCreateTransaction(this.database.getRdbStore());
      try {
        const result = await work(transaction);
        await transaction.commit();
        return result;
      } catch (error) {
        try { await transaction.rollback(); } catch (_) {}
        throw error instanceof Error ? error : new Error(String(error));
      }
    });
  }

  private queueWrite<T>(operation: () => Promise<T>): Promise<T> {
    const pending = this.writeQueue.then(operation);
    this.writeQueue = pending.then(() => {}, () => {});
    return pending;
  }

  async runInReadSnapshot<T>(work: (snapshot: LibraryRepository) => Promise<T>): Promise<T> {
    const transaction = await safeRdbCreateTransaction(this.database.getRdbStore(), relationalStore.TransactionType.DEFERRED);
    try {
      const result = await work(new ArkDataLibraryRepository(this.database, transaction));
      await transaction.commit();
      return result;
    } catch (error) {
      try { await transaction.rollback(); } catch (_) {}
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  private writeQuery(sql: string, args?: relationalStore.ValueType[]): Promise<void> {
    return safeRdbExec(this.database.getRdbStore(), sql, args, this.writeTransaction);
  }

  private readQuery(sql: string, args?: relationalStore.ValueType[]): Promise<relationalStore.ResultSet> {
    return safeRdbQuery(this.writeTransaction ?? this.readTransaction ?? this.database.getRdbStore(), sql, args);
  }

  async listManga(query?: string, categoryId?: string, favoriteOnly?: boolean, downloadedOnly?: boolean,
    filters?: ShelfFilters): Promise<MangaSummary[]> {
    const q: string = (query ?? '').trim();
    const cat: string = categoryId ?? '';
    let sql: string = MANGA_SELECT + ' FROM manga';
    const args: relationalStore.ValueType[] = [];
    const conditions: string[] = [];
    // Browsing a source writes a non-favorite manga row so chapters can satisfy
    // their foreign key; the shelf only wants favorites.
    if (favoriteOnly === true) conditions.push('favorite = 1');
    const downloaded = "(id LIKE 'local-cbz-%' OR id IN (SELECT manga_id FROM chapter WHERE is_downloaded = 1))";
    if (downloadedOnly === true) conditions.push(downloaded);
    if (q.length > 0) {
      conditions.push('instr(lower(title), lower(?)) > 0');
      args.push(q);
    }
    if (cat.length > 0) {
      conditions.push('id IN (SELECT manga_id FROM manga_category WHERE category_id = ?)');
      args.push(cat);
    }
    if (filters) {
      if (downloadedOnly !== true) addShelfFilter(conditions, filters.downloaded, downloaded);
      addShelfFilter(conditions, filters.unread, VISIBLE_SHELF_CHAPTER + 'c.is_read = 0)');
      addShelfFilter(conditions, filters.started, VISIBLE_SHELF_CHAPTER + 'c.is_read = 1)');
      addShelfFilter(conditions, filters.bookmarked, VISIBLE_SHELF_CHAPTER + 'c.bookmark = 1)');
      addShelfFilter(conditions, filters.completed, "COALESCE(json_extract(backup_details_json, '$.status'), 0) = 2");
      addShelfFilter(conditions, filters.customInterval ?? 'DISABLED',
        'id IN (SELECT manga_id FROM manga_sort_meta WHERE fetch_interval < 0)');
      const mangaUpdates = filters.mangaUpdates ?? 'DISABLED';
      if (filters.mangaUpdatesAccountId && mangaUpdates !== 'DISABLED') {
        addShelfFilter(conditions, mangaUpdates, 'EXISTS (SELECT 1 FROM json_each(backup_details_json, \'$.tracking\') ' +
          `WHERE json_extract(value, '$.syncId') = ${MANGA_UPDATES_TRACKER_ID} AND json_extract(value, '$.localAccountId') = ?)`);
        args.push(filters.mangaUpdatesAccountId);
      }
    }
    if (conditions.length > 0) sql += ' WHERE ' + conditions.join(' AND ');
    sql += ' ORDER BY title COLLATE NOCASE';
    return this.readMangaRows(sql, args);
  }

  async getManga(mangaId: string): Promise<MangaSummary | undefined> {
    const rows = await this.readMangaRows(MANGA_SELECT + ' FROM manga WHERE id = ?', [mangaId]);
    return rows[0];
  }

  private async readMangaRows(sql: string, args: relationalStore.ValueType[]): Promise<MangaSummary[]> {
    const result: relationalStore.ResultSet = await this.readQuery(sql, args);
    try {
      const rows: MangaSummary[] = [];
      if (!safeResultFirstRow(result)) return rows;
      do {
        const backupDetails = valueAsOptionalString(result, 'backup_details_json');
        rows.push({
          backupDetails: backupDetails ? JSON.parse(backupDetails) as MangaBackupDetails : undefined,
          id: valueAsString(result, 'id'),
          sourceId: valueAsString(result, 'source_id'),
          title: valueAsString(result, 'title'),
          coverUri: valueAsOptionalString(result, 'cover_uri'),
          customCoverUri: valueAsOptionalString(result, 'custom_cover_uri'),
          favorite: valueAsNumber(result, 'favorite') !== 0,
          unreadCount: valueAsNumber(result, 'unread_count')
        });
      } while (safeResultNextRow(result));
      return rows;
    } finally {
      safeResultClose(result);
    }
  }

  async getTracking(mangaId: string, trackerId: number): Promise<BackupTracking | undefined> {
    const rows = await safeRdbQuery(this.database.getRdbStore(),
      `SELECT track.value AS track FROM manga, json_each(manga.backup_details_json, '$.tracking') AS track
       WHERE manga.id = ? AND json_extract(track.value, '$.syncId') = ?`, [mangaId, trackerId]);
    try {
      if (!safeResultFirstRow(rows)) return undefined;
      const value = valueAsOptionalString(rows, 'track');
      return value ? JSON.parse(value) as BackupTracking : undefined;
    } finally { safeResultClose(rows); }
  }

  async saveTracking(mangaId: string, trackerId: number, tracking?: BackupTracking): Promise<void> {
    await safeRdbExec(this.database.getRdbStore(),
      `UPDATE manga SET backup_details_json = json_set(
        COALESCE(backup_details_json, '{"genre":[],"status":0}'), '$.tracking',
        (SELECT json_group_array(json(item)) FROM (
          SELECT value AS item FROM json_each(manga.backup_details_json, '$.tracking')
          WHERE json_extract(value, '$.syncId') != ?
          UNION ALL SELECT ? WHERE ? = 1
        ))) WHERE id = ?`, [trackerId, tracking ? JSON.stringify(tracking) : 'null', tracking ? 1 : 0, mangaId]);
  }

  async getMangaNotes(mangaId: string): Promise<string> {
    const rows = await this.readQuery(
      'SELECT backup_details_json FROM manga WHERE id = ?', [mangaId]);
    try {
      if (!safeResultFirstRow(rows)) return '';
      const details = valueAsOptionalString(rows, 'backup_details_json');
      return details ? (JSON.parse(details) as MangaBackupDetails).notes ?? '' : '';
    } finally { safeResultClose(rows); }
  }

  async saveMangaNotes(mangaId: string, notes: string): Promise<void> {
    await this.writeQuery(
      `UPDATE manga SET backup_details_json = json_set(
        COALESCE(backup_details_json, '{"genre":[],"status":0}'), '$.notes', ?) WHERE id = ?`,
      [notes, mangaId]);
  }

  async setMangaCustomCover(mangaId: string, uri?: string): Promise<void> {
    await this.writeQuery('UPDATE manga SET custom_cover_uri = ? WHERE id = ?',
      [uri ?? null, mangaId]);
  }

  async setMangaFavorite(mangaId: string, favorite: boolean): Promise<void> {
    const write = (): Promise<void> => this.writeQuery('UPDATE manga SET favorite = ?, updated_at = ? WHERE id = ?',
      [favorite ? 1 : 0, Date.now(), mangaId]);
    await (this.writeTransaction ? write() : this.queueWrite(write));
  }

  async saveManga(manga: MangaSummary, mode?: 'insertIfMissing'): Promise<void> {
    const values: ValuesBucket = {
      id: manga.id,
      source_id: manga.sourceId,
      url_path_query: mangaUrlPath(manga.id, manga.sourceId),
      title: manga.title,
      cover_uri: manga.coverUri ?? null,
      favorite: manga.favorite ? 1 : 0,
      unread_count: manga.unreadCount,
      updated_at: Date.now()
    };
    if (manga.backupDetails) values.backup_details_json = JSON.stringify(manga.backupDetails);
    // NOT ON_CONFLICT_REPLACE: SQLite implements that as DELETE + INSERT, and
    // `chapter.manga_id` declares ON DELETE CASCADE, so re-saving an existing
    // manga would silently wipe its whole chapter list (and, through
    // `page.chapter_id`, every page, plus reading progress and history). An
    // explicit update-then-insert keeps the row identity intact.
    const store = this.writeTransaction ?? this.database.getRdbStore();
    if (mode !== 'insertIfMissing') {
      const updated: number = await safeRdbUpdate(store, 'manga', values, 'id', manga.id);
      if (updated !== 0) return;
    }
    await safeRdbInsert(store, 'manga', values, relationalStore.ConflictResolution.ON_CONFLICT_IGNORE);
  }

  async saveMangaSortMeta(mangaId: string, meta: MangaSortMeta): Promise<void> {
    const values: ValuesBucket = {
      manga_id: mangaId,
      date_added: meta.dateAdded ?? null,
      last_read: meta.lastRead ?? null,
      latest_upload: meta.latestUpload ?? null,
      chapter_fetched_at: meta.chapterFetchedAt ?? null,
      total_chapters: meta.totalChapters ?? null,
      last_update: meta.lastUpdate ?? null,
      fetch_interval: meta.fetchInterval ?? null,
      next_update_at: meta.nextUpdateAt ?? null
    };
    // NOT ON_CONFLICT_REPLACE for the same reason as manga: keep row identity.
    // This table has no FK, but update-then-insert is still the predictable path.
    const store = this.writeTransaction ?? this.database.getRdbStore();
    const updated: number = await safeRdbUpdate(store, 'manga_sort_meta', values, 'manga_id', mangaId);
    if (updated === 0) {
      await safeRdbInsert(store, 'manga_sort_meta', values, relationalStore.ConflictResolution.ON_CONFLICT_IGNORE);
    }
  }

  async getMangaReleaseMeta(mangaId: string): Promise<MangaSortMeta | undefined> {
    const result = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT last_update, fetch_interval, next_update_at FROM manga_sort_meta WHERE manga_id = ?', [mangaId]);
    try {
      if (!safeResultFirstRow(result)) return undefined;
      return {
        lastUpdate: valueAsOptionalNumber(result, 'last_update'),
        fetchInterval: valueAsOptionalNumber(result, 'fetch_interval'),
        nextUpdateAt: valueAsOptionalNumber(result, 'next_update_at')
      };
    } finally {
      safeResultClose(result);
    }
  }

  async saveMangaReleaseMeta(mangaId: string, fetchInterval: number, nextUpdateAt: number, lastUpdate?: number): Promise<void> {
    await safeRdbExec(this.database.getRdbStore(),
      'INSERT INTO manga_sort_meta (manga_id, fetch_interval, next_update_at, last_update) VALUES (?, ?, ?, ?) ' +
      'ON CONFLICT(manga_id) DO UPDATE SET fetch_interval = excluded.fetch_interval, next_update_at = excluded.next_update_at, ' +
      'last_update = COALESCE(excluded.last_update, manga_sort_meta.last_update)',
      [mangaId, fetchInterval, nextUpdateAt, lastUpdate ?? null]);
  }

  async updateMangaRemoteDisplay(mangaId: string, sourceId: string, title?: string, coverUri?: string,
    metadata?: MangaBackupDetails): Promise<void> {
    await this.writeQuery(
      'UPDATE manga SET title = COALESCE(?, title), cover_uri = COALESCE(?, cover_uri), ' +
      "backup_details_json = CASE WHEN ? IS NULL THEN backup_details_json ELSE json_patch(COALESCE(backup_details_json, '{}'), ?) END, " +
      'updated_at = ? WHERE id = ? AND source_id = ?',
      [title ?? null, coverUri ?? null, metadata ? 1 : null, metadata ? JSON.stringify(metadata) : '{}',
        Date.now(), mangaId, sourceId]);
  }

  private readStoredSortMeta(row: relationalStore.ResultSet): MangaSortMeta {
    return {
      dateAdded: valueAsOptionalNumber(row, 'date_added'),
      lastRead: valueAsOptionalNumber(row, 'last_read'),
      latestUpload: valueAsOptionalNumber(row, 'latest_upload'),
      chapterFetchedAt: valueAsOptionalNumber(row, 'chapter_fetched_at'),
      totalChapters: valueAsOptionalNumber(row, 'total_chapters'),
      lastUpdate: valueAsOptionalNumber(row, 'last_update'),
      fetchInterval: valueAsOptionalNumber(row, 'fetch_interval'),
      nextUpdateAt: valueAsOptionalNumber(row, 'next_update_at')
    };
  }

  async getStoredMangaSortMeta(mangaId: string): Promise<MangaSortMeta | undefined> {
    const row = await this.readQuery('SELECT * FROM manga_sort_meta WHERE manga_id = ?', [mangaId]);
    try {
      return safeResultFirstRow(row) ? this.readStoredSortMeta(row) : undefined;
    } finally {
      safeResultClose(row);
    }
  }

  async listMangaSortMeta(): Promise<Map<string, MangaSortMeta>> {
    const rows: Map<string, MangaSortMeta> = new Map<string, MangaSortMeta>();
    const stored: relationalStore.ResultSet = await this.readQuery(
      'SELECT manga_id, date_added, last_read, latest_upload, chapter_fetched_at, total_chapters, last_update, fetch_interval, next_update_at FROM manga_sort_meta');
    try {
      if (safeResultFirstRow(stored)) {
        do {
          const id: string = valueAsString(stored, 'manga_id');
          rows.set(id, this.readStoredSortMeta(stored));
        } while (safeResultNextRow(stored));
      }
    } finally {
      safeResultClose(stored);
    }

    // Live overlay 1: real chapter count from the chapter table. A backup
    // snapshot must not freeze TOTAL_CHAPTERS at its import-time value.
    //
    // Same anti-join as MANGA_SELECT and upstream libraryView.sq: chapters of a
    // hidden scanlation group do not count toward TOTAL_CHAPTERS, so the shelf
    // sort agrees with the chapter list the user actually sees (§112.6). A
    // chapter whose scanlator is NULL can never match an exclusion row, so it
    // is always counted.
    // `COUNT(CASE WHEN es.scanlator IS NULL ...)` rather than a WHERE clause:
    // when EVERY chapter of a manga is hidden a WHERE would drop the whole
    // group, leaving a stale backup snapshot instead of 0. Upstream expresses
    // the same thing as `coalesce(C.total, 0)` on the LEFT JOIN subquery.
    const counts: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT c.manga_id, COUNT(CASE WHEN es.scanlator IS NULL THEN 1 END) AS total FROM chapter c ' +
      'LEFT JOIN excluded_scanlators es ON es.manga_id = c.manga_id AND es.scanlator = c.scanlator ' +
      'GROUP BY c.manga_id');
    try {
      if (safeResultFirstRow(counts)) {
        do {
          const id: string = valueAsString(counts, 'manga_id');
          const prev: MangaSortMeta | undefined = rows.get(id);
          const meta: MangaSortMeta = {
            dateAdded: prev ? prev.dateAdded : undefined,
            lastRead: prev ? prev.lastRead : undefined,
            latestUpload: prev ? prev.latestUpload : undefined,
            chapterFetchedAt: prev ? prev.chapterFetchedAt : undefined,
            totalChapters: valueAsNumber(counts, 'total'),
            lastUpdate: prev ? prev.lastUpdate : undefined,
            fetchInterval: prev?.fetchInterval,
            nextUpdateAt: prev?.nextUpdateAt
          };
          rows.set(id, meta);
        } while (safeResultNextRow(counts));
      }
    } finally {
      safeResultClose(counts);
    }

    // Live overlay 2: newest local read time. Reading a chapter locally must
    // move the manga under LAST_READ even if the backup had an older value.
    const reads: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT manga_id, MAX(read_at) AS last_read FROM reading_history GROUP BY manga_id');
    try {
      if (safeResultFirstRow(reads)) {
        do {
          const id: string = valueAsString(reads, 'manga_id');
          const fresh: number = valueAsNumber(reads, 'last_read');
          const prev: MangaSortMeta | undefined = rows.get(id);
          const stale: number = prev && prev.lastRead !== undefined ? prev.lastRead : 0;
          if (fresh > stale) {
            const meta: MangaSortMeta = {
              dateAdded: prev ? prev.dateAdded : undefined,
              lastRead: fresh,
              latestUpload: prev ? prev.latestUpload : undefined,
              chapterFetchedAt: prev ? prev.chapterFetchedAt : undefined,
              totalChapters: prev ? prev.totalChapters : undefined,
              lastUpdate: prev ? prev.lastUpdate : undefined,
              fetchInterval: prev?.fetchInterval,
              nextUpdateAt: prev?.nextUpdateAt
            };
            rows.set(id, meta);
          }
        } while (safeResultNextRow(reads));
      }
    } finally {
      safeResultClose(reads);
    }
    return rows;
  }

  async removeManga(mangaId: string): Promise<void> {
    await safeRdbExec(this.database.getRdbStore(), 'DELETE FROM manga_sort_meta WHERE manga_id = ?', [mangaId]);
    await safeRdbExec(this.database.getRdbStore(), 'DELETE FROM manga_chapter_prefs WHERE manga_id = ?', [mangaId]);
    await safeRdbExec(this.database.getRdbStore(), 'DELETE FROM manga_reader_settings WHERE manga_id = ?', [mangaId]);
    await safeRdbExec(this.database.getRdbStore(), 'DELETE FROM local_comic_fingerprint WHERE manga_id = ?', [mangaId]);
    // ON DELETE CASCADE would handle this row too, but every other per-manga
    // table is cleared explicitly here so the order is obvious; leaving one
    // table implicit makes it easy to add a sibling later and forget the FK.
    await safeRdbExec(this.database.getRdbStore(), 'DELETE FROM excluded_scanlators WHERE manga_id = ?', [mangaId]);
    await safeRdbExec(this.database.getRdbStore(), 'DELETE FROM manga WHERE id = ?', [mangaId]);
  }

  async countClearableManga(): Promise<number> {
    return this.readClearableMangaCount(await safeRdbQuery(this.database.getRdbStore(), CLEARABLE_MANGA_COUNT));
  }

  private readClearableMangaCount(result: relationalStore.ResultSet): number {
    try {
      return safeResultFirstRow(result) ? valueAsNumber(result, 'total') : 0;
    } finally { safeResultClose(result); }
  }

  async clearCachedManga(): Promise<number> {
    const transaction = await safeRdbCreateTransaction(this.database.getRdbStore());
    try {
      const count = this.readClearableMangaCount(await transaction.querySql(CLEARABLE_MANGA_COUNT));
      if (count > 0) {
        const ids = `SELECT id FROM manga WHERE ${CLEARABLE_MANGA_WHERE}`;
        await transaction.execute(`DELETE FROM page WHERE chapter_id IN (SELECT id FROM chapter WHERE manga_id IN (${ids}))`);
        for (const table of ['manga_sort_meta', 'manga_chapter_prefs', 'local_comic_fingerprint', 'chapter']) {
          await transaction.execute(`DELETE FROM ${table} WHERE manga_id IN (${ids})`);
        }
        await transaction.execute(`DELETE FROM manga WHERE ${CLEARABLE_MANGA_WHERE}`);
      }
      await transaction.commit();
      return count;
    } catch (error) {
      try { await transaction.rollback(); } catch (_) { /* The SDK may have closed the transaction. */ }
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  async removeLocalComic(mangaId: string, directory: string): Promise<string[] | undefined> {
    const key: string | undefined = localComicKey(mangaId);
    if (!key) return undefined;
    const transaction: relationalStore.Transaction = await safeRdbCreateTransaction(this.database.getRdbStore());
    try {
      const target: relationalStore.ResultSet = await transaction.querySql(
        "SELECT 1 FROM manga WHERE id = ? AND source_id = ''", [mangaId]);
      let exists: boolean;
      try { exists = safeResultFirstRow(target); } finally { safeResultClose(target); }
      if (!exists) {
        await transaction.rollback();
        return undefined;
      }
      const pages: PageDescriptor[] = readChapterPages(await transaction.querySql(
        'SELECT p.page_index, p.url, p.headers_json, p.local_uri, p.rule_revision FROM page p JOIN chapter c ON c.id = p.chapter_id WHERE c.manga_id = ?',
        [mangaId]));
      const candidates: Set<string> = new Set<string>();
      for (const page of pages) {
        for (const uri of [page.url, page.localUri ?? '']) {
          const path: string | undefined = localComicPagePath(uri, directory, mangaId, page.index);
          if (path) candidates.add(path);
        }
      }
      await transaction.execute('DELETE FROM page WHERE chapter_id IN (SELECT id FROM chapter WHERE manga_id = ?)', [mangaId]);
      for (const table of ['reading_history', 'reading_progress', 'download_task', 'manga_category',
        'manga_sort_meta', 'manga_chapter_prefs', 'manga_reader_settings', 'local_comic_fingerprint', 'excluded_scanlators', 'chapter']) {
        await transaction.delete(new relationalStore.RdbPredicates(table).equalTo('manga_id', mangaId));
      }
      const manga = new relationalStore.RdbPredicates('manga').equalTo('id', mangaId).equalTo('source_id', '');
      if (await transaction.delete(manga) !== 1) throw new Error('无法移除本地漫画');
      if (candidates.size > 0) {
        const prefix: string = `${directory}/${key}-`;
        const uriPrefix: string = `file://${prefix}`;
        const refs: relationalStore.ResultSet = await transaction.querySql(
          'SELECT uri FROM (SELECT url AS uri FROM page UNION ALL SELECT local_uri FROM page ' +
          'UNION ALL SELECT cover_uri FROM manga UNION ALL SELECT custom_cover_uri FROM manga) ' +
          'WHERE instr(uri, ?) = 1 OR instr(uri, ?) = 1', [prefix, uriPrefix]);
        try {
          if (safeResultFirstRow(refs)) {
            do {
              const path: string | undefined = localComicPagePath(valueAsString(refs, 'uri'), directory, mangaId);
              if (path) candidates.delete(path);
            } while (safeResultNextRow(refs));
          }
        } finally { safeResultClose(refs); }
      }
      await transaction.commit();
      return Array.from(candidates);
    } catch (error) {
      try { await transaction.rollback(); } catch (_) { /* The SDK may have closed the transaction. */ }
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  async findLocalComicByFingerprint(fingerprint: string): Promise<string | undefined> {
    const result: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(),
      "SELECT f.manga_id FROM local_comic_fingerprint f JOIN manga m ON m.id = f.manga_id WHERE f.fingerprint = ? AND m.source_id = ''",
      [fingerprint]);
    try {
      return safeResultFirstRow(result) ? valueAsString(result, 'manga_id') : undefined;
    } finally { safeResultClose(result); }
  }

  async saveLocalComicFingerprint(fingerprint: string, mangaId: string): Promise<void> {
    if (!/^[0-9a-f]{64}$/.test(fingerprint) || !localComicKey(mangaId)) throw new Error('本地漫画指纹无效');
    await this.writeQuery(
      "INSERT INTO local_comic_fingerprint (fingerprint, manga_id) VALUES (?, (SELECT id FROM manga WHERE id = ? AND source_id = ''))",
      [fingerprint, mangaId]);
  }

  async getChapterFlags(mangaId: string): Promise<string> {
    const result: relationalStore.ResultSet = await this.readQuery(
      'SELECT flags FROM manga_chapter_prefs WHERE manga_id = ?', [mangaId]);
    try {
      if (!safeResultFirstRow(result)) return '0';
      return valueAsOptionalString(result, 'flags') ?? '0';
    } finally {
      safeResultClose(result);
    }
  }

  async saveChapterFlags(mangaId: string, flags: string): Promise<void> {
    const values: ValuesBucket = { manga_id: mangaId, flags, updated_at: Date.now() };
    const store: relationalStore.RdbStore = this.database.getRdbStore();
    // Update-then-insert, never ON_CONFLICT_REPLACE: REPLACE is DELETE+INSERT and
    // would fire any future cascade on this row.
    const updated: number = await safeRdbUpdate(store, 'manga_chapter_prefs', values, 'manga_id', mangaId);
    if (updated === 0) await safeRdbInsert(store, 'manga_chapter_prefs', values);
  }

  async saveChapterFlagsIfMissing(mangaId: string, flags: string): Promise<void> {
    await this.writeQuery(
      'INSERT OR IGNORE INTO manga_chapter_prefs (manga_id, flags, updated_at) VALUES (?, ?, ?)',
      [mangaId, flags, Date.now()]);
  }

  /**
   * Scanlation groups this user has hidden for one manga, mirroring upstream
   * `getExcludedScanlatorsByMangaId`. Sorted so the UI renders a stable list.
   */
  async listExcludedScanlators(mangaId: string): Promise<string[]> {
    const result: relationalStore.ResultSet = await this.readQuery(
      'SELECT scanlator FROM excluded_scanlators WHERE manga_id = ? ORDER BY scanlator', [mangaId]);
    try {
      const rows: string[] = [];
      if (!safeResultFirstRow(result)) return rows;
      do {
        const value: string | undefined = valueAsOptionalString(result, 'scanlator');
        if (value !== undefined) rows.push(value);
      } while (safeResultNextRow(result));
      return rows;
    } finally { safeResultClose(result); }
  }

  /**
   * Replaces the whole exclusion set for one manga in a single transaction.
   *
   * A per-group toggle would leave the set half-applied if the app died between
   * the delete and the insert, and the UI always has the complete desired set
   * anyway, so this does a delete-all-then-insert-all. Running inside a
   * transaction means a mid-way failure rolls back to the previous set rather
   * than silently clearing every exclusion.
   */
  async saveExcludedScanlators(mangaId: string, scanlators: string[]): Promise<void> {
    await this.withWriteTransaction(async (transaction: relationalStore.Transaction): Promise<void> => {
      await transaction.execute('DELETE FROM excluded_scanlators WHERE manga_id = ?', [mangaId]);
      for (const scanlator of scanlators) {
        // Upstream `Chapter.copyFrom` normalizes `scanlator?.ifBlank { null }`,
        // and `availableScanlators()` skips blank groups, so a whitespace-only
        // name is never a real group. Filtering it here (not just the empty
        // string) keeps the SQL `=` join from hiding a blank-scanlator chapter —
        // which the in-memory mirror's NULL/blank guard already refuses to do.
        if (scanlator.trim().length === 0) continue;
        const values: ValuesBucket = { manga_id: mangaId, scanlator };
        await safeRdbInsert(transaction, 'excluded_scanlators', values);
      }
    });
  }

  async mergeExcludedScanlators(mangaId: string, scanlators: string[]): Promise<void> {
    for (const scanlator of scanlators) {
      if (scanlator.trim().length === 0) continue;
      await this.writeQuery('INSERT OR IGNORE INTO excluded_scanlators (manga_id, scanlator) VALUES (?, ?)',
        [mangaId, scanlator]);
    }
  }

  async listUpdates(hideExcludedScanlators: boolean = false, recentAfter?: number, fetchedAfter?: number): Promise<UpdateItem[]> {
    const filter = hideExcludedScanlators
      ? ' AND NOT EXISTS (SELECT 1 FROM excluded_scanlators es WHERE es.manga_id = c.manga_id AND es.scanlator = c.scanlator)'
      : '';
    const conditions = recentAfter === undefined ? 'c.is_read = 0'
      : 'm.favorite = 1 AND CAST(c.date_fetch AS INTEGER) > COALESCE(sm.date_added, 0) ' +
        'AND (COALESCE(NULLIF(CAST(c.date_upload AS INTEGER), 0), CAST(c.date_fetch AS INTEGER)) > ?' +
        (fetchedAfter === undefined ? ')' : ' OR CAST(c.date_fetch AS INTEGER) > ?)');
    const args = recentAfter === undefined ? [] : fetchedAfter === undefined ? [recentAfter] : [recentAfter, fetchedAfter];
    const result: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT c.id AS chapter_id, c.manga_id, m.title AS manga_title, c.name AS chapter_name, c.page_count, ' +
      'c.updated_at, c.date_fetch, COALESCE(m.custom_cover_uri, m.cover_uri) AS cover_uri, c.is_read, c.bookmark, c.is_downloaded, ' +
      'COALESCE(p.page_index, (SELECT h.page_index FROM reading_history h WHERE h.chapter_id = c.id ' +
      'ORDER BY h.read_at DESC LIMIT 1), c.backup_page_index, 0) AS last_page_read, COALESCE(p.scroll_ratio > 0, 0) AS has_page_offset ' +
      'FROM chapter c JOIN manga m ON m.id = c.manga_id LEFT JOIN manga_sort_meta sm ON sm.manga_id = m.id ' +
      'LEFT JOIN reading_progress p ON p.manga_id = c.manga_id AND p.chapter_id = c.id WHERE ' +
      conditions + filter + ' ORDER BY CAST(c.date_fetch AS INTEGER) DESC, c.updated_at DESC' +
      (recentAfter === undefined ? '' : ' LIMIT 500'), args);
    try {
      const rows: UpdateItem[] = [];
      if (!safeResultFirstRow(result)) return rows;
      do {
        rows.push({
          chapterId: valueAsString(result, 'chapter_id'),
          mangaId: valueAsString(result, 'manga_id'),
          mangaTitle: valueAsString(result, 'manga_title'),
          chapterName: valueAsString(result, 'chapter_name'),
          pageCount: valueAsNumber(result, 'page_count'),
          updatedAt: valueAsNumber(result, 'updated_at'),
          dateFetch: valueAsOptionalString(result, 'date_fetch'),
          coverUri: valueAsOptionalString(result, 'cover_uri'),
          read: valueAsNumber(result, 'is_read') !== 0,
          bookmark: valueAsNumber(result, 'bookmark') !== 0,
          downloaded: valueAsNumber(result, 'is_downloaded') !== 0,
          lastPageRead: valueAsNumber(result, 'last_page_read'),
          hasPageOffset: valueAsNumber(result, 'has_page_offset') !== 0
        });
      } while (safeResultNextRow(result));
      return rows;
    } finally { safeResultClose(result); }
  }

  async listChapters(mangaId: string): Promise<ChapterSummary[]> {
    const result: relationalStore.ResultSet = await this.readQuery(
      'SELECT c.id, c.manga_id, c.name, c.chapter_number, c.is_read, c.is_downloaded, c.page_count, ' +
      'c.date_fetch, c.date_upload, c.bookmark, c.source_order, c.scanlator, COALESCE(h.page_index, c.backup_page_index) AS last_page_read ' +
      'FROM chapter c LEFT JOIN (' +
      'SELECT chapter_id, page_index, ROW_NUMBER() OVER (PARTITION BY chapter_id ORDER BY read_at DESC, rowid DESC) AS position_rank ' +
      'FROM reading_history WHERE manga_id = ?) h ON h.chapter_id = c.id AND h.position_rank = 1 ' +
      'WHERE c.manga_id = ? ORDER BY c.chapter_number DESC', [mangaId, mangaId]
    );
    try {
      const rows: ChapterSummary[] = [];
      if (!safeResultFirstRow(result)) return rows;
      do {
        rows.push({
          id: valueAsString(result, 'id'),
          mangaId: valueAsString(result, 'manga_id'),
          name: valueAsString(result, 'name'),
          chapterNumber: safeResultDouble(result, safeResultColumnIndex(result, 'chapter_number')),
          read: valueAsNumber(result, 'is_read') !== 0,
          downloaded: valueAsNumber(result, 'is_downloaded') !== 0,
          pageCount: valueAsNumber(result, 'page_count'),
          bookmark: valueAsNumber(result, 'bookmark') !== 0,
          dateFetch: valueAsOptionalString(result, 'date_fetch'),
          dateUpload: valueAsOptionalString(result, 'date_upload'),
          lastPageRead: valueAsOptionalNumber(result, 'last_page_read'),
          // Null for rows written before v20; the list says so instead of
          // pretending they are ordinal 0.
          sourceOrder: valueAsOptionalNumber(result, 'source_order'),
          scanlator: valueAsOptionalString(result, 'scanlator')
        });
      } while (safeResultNextRow(result));
      return rows;
    } finally {
      safeResultClose(result);
    }
  }

  async saveChapter(chapter: ChapterSummary): Promise<void> {
    const values: ValuesBucket = {
      id: chapter.id,
      manga_id: chapter.mangaId,
      name: chapter.name,
      chapter_number: chapter.chapterNumber,
      is_read: chapter.read ? 1 : 0,
      is_downloaded: chapter.downloaded ? 1 : 0,
      page_count: chapter.pageCount,
      updated_at: Date.now()
    };
    if (chapter.dateFetch !== undefined) values['date_fetch'] = chapter.dateFetch;
    if (chapter.dateUpload !== undefined) values['date_upload'] = chapter.dateUpload;
    if (chapter.bookmark !== undefined) values['bookmark'] = chapter.bookmark ? 1 : 0;
    if (chapter.sourceOrder !== undefined) values['source_order'] = chapter.sourceOrder;
    if (chapter.scanlator !== undefined) values['scanlator'] = chapter.scanlator;
    // Updating metadata must preserve page rows linked by ON DELETE CASCADE.
    const store = this.writeTransaction ?? this.database.getRdbStore();
    const updated: number = await safeRdbUpdate(store, 'chapter', values, 'id', chapter.id);
    if (updated === 0) await safeRdbInsert(store, 'chapter', values);
  }

  async saveRemoteChapter(chapter: RemoteChapterMetadata): Promise<void> {
    await this.saveRemoteChapters(chapter.mangaId, [chapter]);
  }

  private async writeRemoteChapter(chapter: RemoteChapterMetadata, transaction: relationalStore.Transaction): Promise<void> {
    const sql =
      'INSERT INTO chapter (id, manga_id, name, chapter_number, updated_at, date_fetch, date_upload, source_order, scanlator) ' +
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET ' +
      'name = excluded.name, chapter_number = excluded.chapter_number, updated_at = excluded.updated_at, ' +
      'date_upload = COALESCE(excluded.date_upload, chapter.date_upload), source_order = excluded.source_order, ' +
      'scanlator = COALESCE(excluded.scanlator, chapter.scanlator) ' +
      'WHERE chapter.name IS NOT excluded.name OR chapter.chapter_number IS NOT excluded.chapter_number ' +
      'OR chapter.source_order IS NOT excluded.source_order ' +
      'OR chapter.date_upload IS NOT COALESCE(excluded.date_upload, chapter.date_upload) ' +
      'OR chapter.scanlator IS NOT COALESCE(excluded.scanlator, chapter.scanlator)';
    const args: relationalStore.ValueType[] = [chapter.id, chapter.mangaId, chapter.name, chapter.chapterNumber,
      Date.now(), chapter.dateFetch ?? null, chapter.dateUpload ?? null, chapter.sourceOrder, chapter.scanlator ?? null];
    await safeTransactionExec(transaction, sql, args);
  }

  saveRemoteChapters(mangaId: string, chapters: RemoteChapterMetadata[]): Promise<string[]> {
    if (chapters.length === 0) return Promise.resolve([]);
    return this.withWriteTransaction((transaction: relationalStore.Transaction) =>
      this.writeRemoteChapters(mangaId, chapters, transaction));
  }

  private async writeRemoteChapters(mangaId: string, chapters: RemoteChapterMetadata[],
    transaction: relationalStore.Transaction): Promise<string[]> {
    const existing = await safeRdbQuery(transaction, 'SELECT id FROM chapter WHERE manga_id = ?', [mangaId]);
    const known = new Set<string>();
    try {
      if (safeResultFirstRow(existing)) {
        do { known.add(safeResultString(existing, 0)); } while (safeResultNextRow(existing));
      }
    } finally {
      safeResultClose(existing);
    }
    const before = await this.catalogWriteCount(transaction);
    const added: string[] = [];
    for (const chapter of chapters) {
      await this.writeRemoteChapter(chapter, transaction);
      if (!known.has(chapter.id)) {
        known.add(chapter.id);
        added.push(chapter.id);
      }
    }
    if (await this.catalogWriteCount(transaction) !== before) {
      await safeTransactionExec(transaction, 'INSERT INTO manga_sort_meta (manga_id, last_update) VALUES (?, ?) ' +
        'ON CONFLICT(manga_id) DO UPDATE SET last_update = excluded.last_update', [mangaId, Date.now()]);
    }
    return added;
  }

  private async catalogWriteCount(transaction: relationalStore.Transaction): Promise<number> {
    const result = await safeRdbQuery(transaction, 'SELECT total_changes()');
    try {
      if (!safeResultFirstRow(result)) throw new Error('无法读取章节写入结果');
      return safeResultLong(result, 0);
    } finally {
      safeResultClose(result);
    }
  }

  async recordHistory(mangaId: string, chapterId: string, pageIndex: number, readAt?: number,
    canWrite?: () => boolean): Promise<void> {
    const when: number = readAt !== undefined && Number.isFinite(readAt) && readAt > 0 ? readAt : Date.now();
    const id = `${mangaId}-${chapterId}`;
    await this.withWriteTransaction(async (transaction: relationalStore.Transaction): Promise<void> => {
      if (canWrite?.() === false) return;
      await transaction.execute(
        'INSERT INTO reading_history (id, manga_id, chapter_id, page_index, read_at) VALUES (?, ?, ?, ?, ?) ' +
        'ON CONFLICT(id) DO UPDATE SET manga_id=excluded.manga_id, chapter_id=excluded.chapter_id, ' +
        'page_index=excluded.page_index, read_at=excluded.read_at, rowid=excluded.rowid',
        [id, mangaId, chapterId, pageIndex, when]);
      await transaction.execute(
        'DELETE FROM reading_history WHERE chapter_id = ? AND id <> ? ' +
        'AND EXISTS (SELECT 1 FROM reading_history WHERE id = ? AND chapter_id = ?)',
        [chapterId, id, id, chapterId]);
      await transaction.execute(
        'UPDATE chapter SET backup_page_index = 0 WHERE id = ? AND manga_id = ? AND backup_page_index > 0',
        [chapterId, mangaId]);
    });
  }

  async getChapterBackupPage(mangaId: string, chapterId: string): Promise<number> {
    const result = await this.readQuery('SELECT backup_page_index FROM chapter WHERE id = ? AND manga_id = ?',
      [chapterId, mangaId]);
    try {
      return safeResultFirstRow(result) ? valueAsNumber(result, 'backup_page_index') : 0;
    } finally { safeResultClose(result); }
  }

  async saveChapterBackupPageIfMissing(mangaId: string, chapterId: string, pageIndex: number): Promise<void> {
    await this.writeQuery(
      'UPDATE chapter SET backup_page_index = ? WHERE id = ? AND manga_id = ? AND backup_page_index IS NULL ' +
      'AND NOT EXISTS (SELECT 1 FROM reading_history WHERE manga_id = chapter.manga_id AND chapter_id = chapter.id) ' +
      'AND NOT EXISTS (SELECT 1 FROM reading_progress WHERE manga_id = chapter.manga_id AND chapter_id = chapter.id)',
      [pageIndex, chapterId, mangaId]);
  }

  async getChapterHistoryPosition(mangaId: string, chapterId: string): Promise<ChapterHistoryPosition | undefined> {
    const result = await this.readQuery(
      'SELECT page_index, read_at FROM reading_history WHERE manga_id = ? AND chapter_id = ? ' +
      'ORDER BY read_at DESC, rowid DESC LIMIT 1', [mangaId, chapterId]);
    try {
      if (!safeResultFirstRow(result)) return undefined;
      return { pageIndex: valueAsNumber(result, 'page_index'), readAt: valueAsNumber(result, 'read_at') };
    } finally {
      safeResultClose(result);
    }
  }

  async listHistory(limit: number = 30): Promise<ReadingHistoryItem[]> {
    const result: relationalStore.ResultSet = await this.readQuery(
      `SELECT h.id, h.manga_id, h.chapter_id, m.title AS manga_title, c.name AS chapter_name, c.chapter_number, h.page_index, h.read_at
       FROM reading_history h JOIN manga m ON m.id = h.manga_id JOIN chapter c ON c.id = h.chapter_id
       ORDER BY h.read_at DESC, h.rowid DESC LIMIT ?`,
      [Math.max(limit, 0)]
    );
    try {
      return this.readHistoryRows(result);
    } finally {
      safeResultClose(result);
    }
  }

  /**
   * One row per manga (its most recent chapter), matching upstream `historyView`,
   * which keeps only `maxReadAtChapterId` per manga. For an equal timestamp the last write sorts first,
   * including updates to an already recorded chapter.
   */
  async listHistoryOverview(limit: number = 30): Promise<ReadingHistoryItem[]> {
    const cap: number = Math.ceil(Math.max(limit, 0));
    if (cap === 0) return [];
    const result: relationalStore.ResultSet = await this.readQuery(
      `WITH ranked_history AS (
         SELECT id, manga_id, chapter_id, page_index, read_at, rowid AS write_order,
           ROW_NUMBER() OVER (PARTITION BY manga_id ORDER BY read_at DESC, rowid DESC) AS position_rank
         FROM reading_history
       )
       SELECT h.id, h.manga_id, h.chapter_id, m.title AS manga_title, c.name AS chapter_name, c.chapter_number, h.page_index, h.read_at
       FROM ranked_history h
       JOIN manga m ON m.id = h.manga_id
       JOIN chapter c ON c.id = h.chapter_id
       WHERE h.position_rank = 1
       ORDER BY h.read_at DESC, h.write_order DESC LIMIT ?`,
      [Number.isSafeInteger(cap) ? cap : -1]
    );
    try {
      return this.readHistoryRows(result);
    } finally {
      safeResultClose(result);
    }
  }

  private readHistoryRows(result: relationalStore.ResultSet): ReadingHistoryItem[] {
    const rows: ReadingHistoryItem[] = [];
    if (!safeResultFirstRow(result)) return rows;
    do {
      rows.push({
        id: valueAsString(result, 'id'),
        mangaId: valueAsString(result, 'manga_id'),
        chapterId: valueAsString(result, 'chapter_id'),
        mangaTitle: valueAsString(result, 'manga_title'),
        chapterName: valueAsString(result, 'chapter_name'),
        chapterNumber: safeResultDouble(result, safeResultColumnIndex(result, 'chapter_number')),
        pageIndex: valueAsNumber(result, 'page_index'),
        readAt: valueAsNumber(result, 'read_at')
      });
    } while (safeResultNextRow(result));
    return rows;
  }

  /**
   * Deleting the row is how this port retires a history entry. Upstream zeroes
   * `last_read` and later prunes the zeroed rows (`removeResettedHistory`); the
   * observable result is the same — the entry leaves the list and no longer feeds
   * the LAST_READ sort — but this port does not track `time_read`, so keeping a
   * zeroed row would only accumulate dead weight.
   *
   * `chapter.is_read` is deliberately untouched: removing history must not
   * unmark the chapter, exactly as upstream's resetHistory leaves `read` alone.
   */
  async removeHistoryEntry(chapterId: string): Promise<void> {
    const write = (): Promise<void> => this.writeQuery('DELETE FROM reading_history WHERE chapter_id = ?', [chapterId]);
    await (this.writeTransaction ? write() : this.queueWrite(write));
  }

  async removeHistoryByManga(mangaId: string): Promise<void> {
    const write = (): Promise<void> => this.writeQuery('DELETE FROM reading_history WHERE manga_id = ?', [mangaId]);
    await (this.writeTransaction ? write() : this.queueWrite(write));
  }

  async clearHistory(): Promise<void> {
    const write = (): Promise<void> => this.writeQuery('DELETE FROM reading_history');
    await (this.writeTransaction ? write() : this.queueWrite(write));
  }

  async markChapterRead(chapterId: string, read: boolean, includeDuplicates: boolean = false,
    canWrite?: () => boolean): Promise<void> {
    const write = async (): Promise<void> => {
      if (canWrite?.() === false) return;
      if (read && includeDuplicates) {
        await this.writeQuery(
          `UPDATE chapter SET is_read = 1, updated_at = ?
           WHERE id = ? OR (is_read = 0 AND (manga_id, chapter_number) =
             (SELECT manga_id, chapter_number FROM chapter WHERE id = ? AND chapter_number >= 0))`,
          [Date.now(), chapterId, chapterId]);
        return;
      }
      const update = read ? 'UPDATE chapter SET is_read = 1, updated_at = ? WHERE id = ?' :
        'UPDATE chapter SET is_read = 0, updated_at = ?, backup_page_index = CASE WHEN backup_page_index IS NOT NULL THEN 0 END ' +
        'WHERE id = ?';
      await this.writeQuery(update, [Date.now(), chapterId]);
    };
    await (this.writeTransaction ? write() : this.queueWrite(write));
  }

  async markChapterBookmarked(chapterId: string, bookmark: boolean): Promise<void> {
    const write = (): Promise<void> => this.writeQuery(
      'UPDATE chapter SET bookmark = ?, updated_at = ? WHERE id = ?', [bookmark ? 1 : 0, Date.now(), chapterId]);
    await (this.writeTransaction ? write() : this.queueWrite(write));
  }

  async markChapterDownloaded(chapterId: string, downloaded: boolean): Promise<void> {
    const write = (): Promise<void> => this.writeQuery(
      'UPDATE chapter SET is_downloaded = ?, updated_at = ? WHERE id = ?', [downloaded ? 1 : 0, Date.now(), chapterId]);
    await (this.writeTransaction ? write() : this.queueWrite(write));
  }

  async listPages(chapterId: string): Promise<PageDescriptor[]> {
    return readChapterPages(await this.readQuery(CHAPTER_PAGES_SELECT, [chapterId]));
  }

  async assertChapterPageRule(chapterId: string, revision: string,
    transaction: relationalStore.Transaction | undefined = this.writeTransaction): Promise<void> {
    return this.assertCurrentSourceRule('SELECT m.source_id FROM chapter ch JOIN manga m ON m.id = ch.manga_id WHERE ch.id = ?',
      chapterId, revision, transaction);
  }

  async assertSourceRule(sourceId: string, revision: string): Promise<void> {
    return this.assertCurrentSourceRule('SELECT ? AS source_id', sourceId, revision, this.writeTransaction);
  }

  private async assertCurrentSourceRule(sourceQuery: string, reference: string, revision: string,
    transaction?: relationalStore.Transaction): Promise<void> {
    const result = await safeRdbQuery(transaction ?? this.database.getRdbStore(),
      `SELECT 1 FROM (${sourceQuery}) requested ` +
      'LEFT JOIN source_catalog original ON original.source_id = requested.source_id AND original.extension_id NOT IN ' +
      '(SELECT extension_id FROM extension_publisher_binding WHERE active = 0) ' +
      'LEFT JOIN source_mapping sm ON sm.original_source_id = requested.source_id ' +
      'JOIN source_catalog c ON c.source_id = COALESCE(original.source_id, sm.mapped_source_id) ' +
      'JOIN source_rule r ON r.source_id = c.source_id ' +
      "WHERE r.revision = ? AND c.enabled = 1 AND c.kind = 'legado' AND c.extension_id NOT IN " +
      '(SELECT extension_id FROM extension_publisher_binding WHERE active = 0)', [reference, revision]);
    try {
      if (!safeResultFirstRow(result)) throw new Error('图源规则已变更，请重新加载后重试');
    } finally { safeResultClose(result); }
  }

  saveChapterPagesIfMissing(chapterId: string, pages: PageDescriptor[]): Promise<PageDescriptor[]> {
    if (pages.length === 0) return this.listPages(chapterId);
    return this.queueWrite(() => this.insertChapterPagesIfMissing(chapterId, pages));
  }

  private async insertChapterPagesIfMissing(chapterId: string, pages: PageDescriptor[]): Promise<PageDescriptor[]> {
    const transaction: relationalStore.Transaction = await safeRdbCreateTransaction(this.database.getRdbStore());
    try {
      const revision = pages[0]?.ruleRevision;
      if (revision) await this.assertChapterPageRule(chapterId, revision, transaction);
      const existing = readChapterPages(await transaction.querySql(CHAPTER_PAGES_SELECT, [chapterId]));
      // Rows with neither a URL nor a local file carry no image (seeded or
      // partially written). They must not count as a populated cache, and they
      // must be cleared before inserting, or their stale ids would coexist with
      // the real ones and the reader would keep showing empty pages.
      if (existing.some((page: PageDescriptor): boolean =>
        (page.url ?? '').length > 0 || (page.localUri ?? '').length > 0)) {
        await transaction.commit();
        return existing;
      }
      if (existing.length > 0) {
        const stale = new relationalStore.RdbPredicates('page');
        stale.equalTo('chapter_id', chapterId);
        await transaction.delete(stale);
      }
      const where = new relationalStore.RdbPredicates('chapter');
      where.equalTo('id', chapterId);
      if (await transaction.update({ page_count: pages.length }, where) !== 1) throw new Error('下载章节不存在');
      for (const page of pages) {
        if (await transaction.insert('page', chapterPageValues(chapterId, page)) < 0) throw new Error('无法保存章节页面');
      }
      await transaction.commit();
      return pages.slice().sort((a: PageDescriptor, b: PageDescriptor): number => a.index - b.index);
    } catch (error) {
      try { await transaction.rollback(); } catch (_) { /* The SDK may have closed the transaction. */ }
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  async clearChapterPages(chapterId: string): Promise<void> {
    await this.writeQuery('DELETE FROM page WHERE chapter_id = ?', [chapterId]);
  }

  async savePage(chapterId: string, page: PageDescriptor): Promise<void> {
    await safeRdbInsert(this.writeTransaction ?? this.database.getRdbStore(), 'page', chapterPageValues(chapterId, page),
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  commitDownloadedPage(taskId: string, chapterId: string, page: PageDescriptor, localUri: string,
    completedPages: number, retiredFiles?: string[]): Promise<'saved' | 'stopped' | 'changed'> {
    return this.queueWrite(() =>
      this.writeDownloadedPage(taskId, chapterId, page, localUri, completedPages, retiredFiles));
  }

  private async writeDownloadedPage(taskId: string, chapterId: string, page: PageDescriptor, localUri: string,
    completedPages: number, retiredFiles?: string[]): Promise<'saved' | 'stopped' | 'changed'> {
    const transaction: relationalStore.Transaction = await safeRdbCreateTransaction(this.database.getRdbStore());
    try {
      const task = new relationalStore.RdbPredicates('download_task');
      task.equalTo('id', taskId).equalTo('chapter_id', chapterId).equalTo('state', 'running');
      if (await transaction.update({ completed_pages: completedPages, updated_at: Date.now() }, task) !== 1) {
        await transaction.rollback();
        return 'stopped';
      }
      const target = new relationalStore.RdbPredicates('page');
      target.equalTo('chapter_id', chapterId).equalTo('page_index', page.index).equalTo('url', page.url);
      if (page.ruleRevision !== undefined) target.equalTo('rule_revision', page.ruleRevision);
      else target.isNull('rule_revision');
      if (page.headers) target.equalTo('headers_json', JSON.stringify(page.headers));
      else target.isNull('headers_json');
      if (page.localUri !== undefined) target.equalTo('local_uri', page.localUri);
      else target.isNull('local_uri');
      if (await transaction.update({ local_uri: localUri }, target) !== 1) {
        await transaction.rollback();
        return 'changed';
      }
      const previousUri = retiredFiles && page.localUri?.startsWith('file://') ? page.localUri : undefined;
      let unreferenced = false;
      if (previousUri && previousUri !== localUri) {
        const path = previousUri.substring(7);
        const refs = await transaction.querySql('SELECT 1 FROM page WHERE local_uri IN (?, ?) OR url IN (?, ?) LIMIT 1',
          [previousUri, path, previousUri, path]);
        try { unreferenced = !safeResultFirstRow(refs); } finally { safeResultClose(refs); }
      }
      await transaction.commit();
      if (previousUri && unreferenced) retiredFiles?.push(previousUri);
      return 'saved';
    } catch (error) {
      try { await transaction.rollback(); } catch (_) { /* The SDK may have closed the transaction. */ }
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  finishDownload(taskId: string, chapterId: string, auditedPages: PageDescriptor[], completedPages: number,
    totalPages: number, allLocal: boolean, archive?: DownloadArchiveCommit): Promise<'saved' | 'stopped' | 'changed'> {
    return this.queueWrite(() =>
      this.writeFinalDownload(taskId, chapterId, auditedPages, completedPages, totalPages, allLocal, archive));
  }

  private async writeFinalDownload(taskId: string, chapterId: string, auditedPages: PageDescriptor[], completedPages: number,
    totalPages: number, allLocal: boolean, archive?: DownloadArchiveCommit): Promise<'saved' | 'stopped' | 'changed'> {
    const transaction: relationalStore.Transaction = await safeRdbCreateTransaction(this.database.getRdbStore());
    try {
      const task = new relationalStore.RdbPredicates('download_task');
      task.equalTo('id', taskId).equalTo('chapter_id', chapterId).equalTo('state', 'running');
      const updated = await transaction.update({
        state: allLocal ? 'completed' : 'failed', completed_pages: completedPages, total_pages: totalPages,
        error: allLocal ? null : '部分页面仍未保存到本地', updated_at: Date.now()
      }, task);
      if (updated !== 1) {
        await transaction.rollback();
        return 'stopped';
      }
      const current = readChapterPages(await transaction.querySql(CHAPTER_PAGES_SELECT, [chapterId]));
      if (!matchingPageSnapshot(auditedPages, current)) {
        await transaction.rollback();
        return 'changed';
      }
      const chapter = new relationalStore.RdbPredicates('chapter');
      chapter.equalTo('id', chapterId);
      if (await transaction.update({ is_downloaded: allLocal ? 1 : 0, updated_at: Date.now() }, chapter) !== 1) {
        await transaction.rollback();
        return 'changed';
      }
      const retired: string[] = [];
      if (allLocal && archive) {
        const chapterPages = new relationalStore.RdbPredicates('page');
        chapterPages.equalTo('chapter_id', chapterId);
        if (await transaction.update({ local_uri: archive.uri }, chapterPages) !== current.length) {
          await transaction.rollback();
          return 'changed';
        }
        const originalUris = new Set<string>();
        for (const page of current) {
          if (page.localUri) originalUris.add(page.localUri);
        }
        for (const uri of originalUris) {
          if (!uri.startsWith('file://')) continue;
          const path = uri.substring(7);
          const refs = await transaction.querySql('SELECT 1 FROM page WHERE local_uri IN (?, ?) OR url IN (?, ?) LIMIT 1',
            [uri, path, uri, path]);
          try { if (!safeResultFirstRow(refs)) retired.push(uri); } finally { safeResultClose(refs); }
        }
      }
      await transaction.commit();
      if (archive) for (const uri of retired) archive.retired.push(uri);
      return 'saved';
    } catch (error) {
      try { await transaction.rollback(); } catch (_) { /* The SDK may have closed the transaction. */ }
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  async reconcileCompletedDownloads(chapterId: string, localPages: number, totalPages: number, auditedPages?: PageDescriptor[]): Promise<void> {
    const complete: boolean = totalPages > 0 && localPages === totalPages;
    if (auditedPages) {
      await this.withWriteTransaction(async (transaction: relationalStore.Transaction): Promise<void> => {
        const current = readChapterPages(await transaction.querySql(CHAPTER_PAGES_SELECT, [chapterId]));
        if (!matchingPageSnapshot(auditedPages, current)) return;
        const task = new relationalStore.RdbPredicates('download_task');
        task.equalTo('chapter_id', chapterId).equalTo('state', complete ? 'failed' : 'completed');
        if (complete) task.equalTo('error', OFFLINE_DOWNLOAD_DAMAGED);
        const updated = await transaction.update({ state: complete ? 'completed' : 'failed', completed_pages: localPages,
          total_pages: totalPages, error: complete ? null : OFFLINE_DOWNLOAD_DAMAGED, updated_at: Date.now() }, task);
        if (!complete || updated > 0) {
          const chapter = new relationalStore.RdbPredicates('chapter');
          chapter.equalTo('id', chapterId).equalTo('is_downloaded', complete ? 0 : 1);
          await transaction.update({ is_downloaded: complete ? 1 : 0 }, chapter);
        }
      });
      return;
    }
    await this.writeQuery(
      "UPDATE download_task SET state = ?, completed_pages = ?, total_pages = ?, error = ?, updated_at = ? WHERE chapter_id = ? AND state = 'completed' AND (? = 0 OR completed_pages != ? OR total_pages != ?)",
      [complete ? 'completed' : 'failed', localPages, totalPages, complete ? null : '章节图片已更新，请重试下载',
        Date.now(), chapterId, complete ? 1 : 0, localPages, totalPages]);
  }

  async getProgress(mangaId: string): Promise<ReaderProgress | undefined> {
    const result: relationalStore.ResultSet = await this.readQuery(
      'SELECT manga_id, chapter_id, page_index, scroll_ratio, updated_at FROM reading_progress WHERE manga_id = ?',
      [mangaId]
    );
    try {
      if (!safeResultFirstRow(result)) return undefined;
      return {
        mangaId: valueAsString(result, 'manga_id'),
        chapterId: valueAsString(result, 'chapter_id'),
        pageIndex: valueAsNumber(result, 'page_index'),
        scrollRatio: safeResultDouble(result, safeResultColumnIndex(result, 'scroll_ratio')),
        updatedAt: valueAsNumber(result, 'updated_at')
      };
    } finally {
      safeResultClose(result);
    }
  }

  async saveProgress(progress: ReaderProgress, canWrite?: () => boolean): Promise<void> {
    const values: ValuesBucket = {
      manga_id: progress.mangaId,
      chapter_id: progress.chapterId,
      page_index: progress.pageIndex,
      scroll_ratio: progress.scrollRatio,
      updated_at: progress.updatedAt
    };
    const write = async (): Promise<void> => {
      for (let attempt: number = 0; ; attempt++) {
        if (canWrite?.() === false) return;
        try {
          const store = this.writeTransaction ?? this.database.getRdbStore();
          await store.insert('reading_progress', values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
          return;
        } catch (error) {
          const code = Number((error as BusinessError).code);
          if (this.writeTransaction || attempt >= 1 || (code !== 14800015 && code !== 14800024 && code !== 14800025)) {
            throw error instanceof Error ? error : new Error(String(error));
          }
          await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 150); });
        }
      }
    };
    await (this.writeTransaction ? write() : this.queueWrite(write));
  }

  async getReaderSettings(): Promise<ReaderSettings> {
    const result: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(), 'SELECT mode, rtl, auto_hide_controls FROM reader_settings WHERE id = 1');
    try {
      if (!safeResultFirstRow(result)) return { mode: '单页', rtl: true, autoHideControls: false };
      return {
        mode: safeResultString(result, safeResultColumnIndex(result, 'mode')) as ReaderMode,
        rtl: safeResultLong(result, safeResultColumnIndex(result, 'rtl')) !== 0,
        autoHideControls: safeResultLong(result, safeResultColumnIndex(result, 'auto_hide_controls')) !== 0
      };
    } finally {
      safeResultClose(result);
    }
  }

  async saveReaderSettings(settings: ReaderSettings): Promise<void> {
    await safeRdbExec(this.database.getRdbStore(), 'UPDATE reader_settings SET mode = ?, rtl = ?, auto_hide_controls = ?, updated_at = ? WHERE id = 1', [settings.mode, settings.rtl ? 1 : 0, settings.autoHideControls ? 1 : 0, Date.now()]);
  }

  async getMangaReaderSettings(mangaId: string): Promise<MangaReaderSettings | undefined> {
    const result: relationalStore.ResultSet = await this.readQuery(
      'SELECT mode, rtl FROM manga_reader_settings WHERE manga_id = ?', [mangaId]);
    try {
      if (!safeResultFirstRow(result)) return undefined;
      const mode: string = valueAsString(result, 'mode');
      if (!READER_MODE_CHOICES.some((choice: ReaderModeChoice): boolean => choice.mode === mode)) return undefined;
      return { mode: mode as ReaderMode, rtl: valueAsNumber(result, 'rtl') !== 0 };
    } finally { safeResultClose(result); }
  }

  async saveMangaReaderSettings(mangaId: string, settings: MangaReaderSettings | undefined): Promise<void> {
    const store: relationalStore.RdbStore = this.database.getRdbStore();
    if (settings === undefined) {
      await safeRdbExec(store, 'DELETE FROM manga_reader_settings WHERE manga_id = ?', [mangaId]);
      return;
    }
    await safeRdbExec(store, 'INSERT OR REPLACE INTO manga_reader_settings (manga_id, mode, rtl) SELECT id, ?, ? FROM manga WHERE id = ?',
      [settings.mode, settings.rtl ? 1 : 0, mangaId]);
  }

  async saveMangaReaderSettingsIfMissing(mangaId: string, settings: MangaReaderSettings): Promise<void> {
    await this.writeQuery(
      'INSERT OR IGNORE INTO manga_reader_settings (manga_id, mode, rtl) SELECT id, ?, ? FROM manga WHERE id = ?',
      [settings.mode, settings.rtl ? 1 : 0, mangaId]);
  }

  async resetMangaReaderSettings(): Promise<void> {
    await safeRdbExec(this.database.getRdbStore(), 'DELETE FROM manga_reader_settings');
  }

  async getUpdateSchedule(): Promise<UpdateScheduleState> {
    const result: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT enabled, last_check_at, interval_ms, last_result, skip_outside_release_period FROM update_schedule WHERE id = 1'
    );
    try {
      if (!safeResultFirstRow(result)) return { enabled: false, lastCheckAt: 0, intervalMs: 0 };
      const lastResultIndex: number = safeResultColumnIndex(result, 'last_result');
      return {
        enabled: valueAsNumber(result, 'enabled') !== 0,
        skipOutsideReleasePeriod: valueAsNumber(result, 'skip_outside_release_period') !== 0,
        lastCheckAt: valueAsNumber(result, 'last_check_at'),
        intervalMs: valueAsNumber(result, 'interval_ms'),
        lastResult: safeResultIsNull(result, lastResultIndex) ? undefined : safeResultString(result, lastResultIndex)
      };
    } finally { safeResultClose(result); }
  }

  async saveReleasePeriodRestriction(enabled: boolean): Promise<void> {
    await safeRdbExec(this.database.getRdbStore(),
      'UPDATE update_schedule SET skip_outside_release_period = ?, updated_at = ? WHERE id = 1',
      [enabled ? 1 : 0, Date.now()]);
  }

  async saveUpdateScheduleSettings(enabled: boolean, intervalMs: number): Promise<void> {
    await safeRdbExec(this.database.getRdbStore(),
      'UPDATE update_schedule SET enabled = ?, interval_ms = ?, updated_at = ? WHERE id = 1',
      [enabled ? 1 : 0, intervalMs, Date.now()]
    );
  }

  async saveUpdateCheckResult(lastCheckAt: number | undefined, lastResult: string): Promise<void> {
    const write = (): Promise<void> => this.writeQuery(
      'UPDATE update_schedule SET last_check_at = COALESCE(?, last_check_at), last_result = ?, updated_at = ? WHERE id = 1',
      [lastCheckAt ?? null, lastResult, Date.now()]
    );
    await (this.writeTransaction ? write() : this.queueWrite(write));
  }

  async getDownloadTask(id: string): Promise<DownloadTask | undefined> {
    return (await this.queryDownloadTasks(id))[0];
  }

  async listDownloadTasks(): Promise<DownloadTask[]> {
    return this.queryDownloadTasks();
  }

  async listBookDownloadBatches(): Promise<BookDownloadBatch[]> {
    const result = await this.readQuery(`SELECT b.manga_id, b.chapter_id, c.is_downloaded
      FROM book_download_batch b JOIN chapter c ON c.id = b.chapter_id AND c.manga_id = b.manga_id
      ORDER BY b.manga_id, b.chapter_id`);
    const batches = new Map<string, BookDownloadBatch>();
    try {
      if (!safeResultFirstRow(result)) return [];
      do {
        const mangaId = safeResultString(result, 0);
        const chapterId = safeResultString(result, 1);
        const batch: BookDownloadBatch = batches.get(mangaId) ?? { mangaId, chapterIds: [], downloadedChapterIds: [] };
        batch.chapterIds.push(chapterId);
        if (safeResultLong(result, 2) === 1) batch.downloadedChapterIds.push(chapterId);
        batches.set(mangaId, batch);
      } while (safeResultNextRow(result));
      return Array.from(batches.values());
    } finally { safeResultClose(result); }
  }

  saveBookDownloadBatch(mangaId: string, chapterIds: string[]): Promise<void> {
    return this.withWriteTransaction(async (transaction: relationalStore.Transaction): Promise<void> => {
      await transaction.execute('DELETE FROM book_download_batch WHERE manga_id = ?', [mangaId]);
      if (chapterIds.length === 0) return;
      const rows = chapterIds.map((chapterId: string): ValuesBucket => ({ manga_id: mangaId, chapter_id: chapterId }));
      if (await transaction.batchInsert('book_download_batch', rows) !== rows.length) {
        throw new Error('无法保存全书下载范围');
      }
    });
  }

  private async queryDownloadTasks(id?: string): Promise<DownloadTask[]> {
    const condition = id === undefined ? 'ORDER BY d.queue_position IS NULL, d.queue_position, d.rowid' : 'WHERE d.id = ?';
    const result: relationalStore.ResultSet = await this.readQuery(`SELECT d.*, m.source_id, s.name AS source_name, c.chapter_number, c.date_upload
      FROM download_task d JOIN manga m ON d.manga_id = m.id JOIN chapter c ON d.chapter_id = c.id
      LEFT JOIN source_catalog s ON s.source_id = m.source_id
      ${condition}`, id === undefined ? [] : [id]);
    try {
      const rows: DownloadTask[] = [];
      if (!safeResultFirstRow(result)) return rows;
      do {
        const errorIndex: number = safeResultColumnIndex(result, 'error');
        rows.push({ id: safeResultString(result, safeResultColumnIndex(result, 'id')), mangaId: safeResultString(result, safeResultColumnIndex(result, 'manga_id')), chapterId: safeResultString(result, safeResultColumnIndex(result, 'chapter_id')), mangaTitle: safeResultString(result, safeResultColumnIndex(result, 'manga_title')), chapterName: safeResultString(result, safeResultColumnIndex(result, 'chapter_name')), state: safeResultString(result, safeResultColumnIndex(result, 'state')) as DownloadState, completedPages: safeResultLong(result, safeResultColumnIndex(result, 'completed_pages')), totalPages: safeResultLong(result, safeResultColumnIndex(result, 'total_pages')), error: safeResultIsNull(result, errorIndex) ? undefined : safeResultString(result, errorIndex), sourceId: valueAsOptionalString(result, 'source_id'), sourceName: valueAsOptionalString(result, 'source_name'),
          chapterNumber: safeResultDouble(result, safeResultColumnIndex(result, 'chapter_number')), dateUpload: valueAsOptionalString(result, 'date_upload'),
          updatedAt: safeResultLong(result, safeResultColumnIndex(result, 'updated_at')) });
      } while (safeResultNextRow(result));
      return rows;
    } finally { safeResultClose(result); }
  }

  async reorderDownloads(ids: string[]): Promise<void> {
    await this.withWriteTransaction(async (transaction: relationalStore.Transaction): Promise<void> => {
      for (let index = 0; index < ids.length; index++) {
        const task = new relationalStore.RdbPredicates('download_task');
        task.equalTo('id', ids[index]);
        await transaction.update({ queue_position: index }, task);
      }
    });
  }

  async saveDownloadTask(task: DownloadTask): Promise<void> {
    const values: ValuesBucket = { id: task.id, manga_id: task.mangaId, chapter_id: task.chapterId, manga_title: task.mangaTitle, chapter_name: task.chapterName, state: task.state, completed_pages: task.completedPages, total_pages: task.totalPages, error: task.error ?? null, updated_at: task.updatedAt };
    const write = async (): Promise<void> => {
      await safeRdbInsert(this.writeTransaction ?? this.database.getRdbStore(), 'download_task', values,
        relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
    };
    await (this.writeTransaction ? write() : this.queueWrite(write));
  }

  async clearCompletedDownloads(): Promise<void> {
    const write = (): Promise<void> => this.writeQuery("DELETE FROM download_task WHERE state = 'completed'");
    await (this.writeTransaction ? write() : this.queueWrite(write));
  }

  async enqueueReadDownloadCleanup(chapterIds: string[], slots: number): Promise<void> {
    await this.withWriteTransaction(async (transaction: relationalStore.Transaction): Promise<void> => {
      for (const id of chapterIds) {
        const pages = readChapterPages(await transaction.querySql(CHAPTER_PAGES_SELECT, [id]));
        await transaction.execute(`INSERT OR IGNORE INTO pending_read_download_cleanup (chapter_id, offset_slots, snapshot_json)
          SELECT id, ?, ? FROM chapter WHERE id = ? AND is_read = 1`, [slots, readCleanupSnapshot(pages), id]);
      }
    });
  }

  async listReadDownloadCleanup(): Promise<string[]> {
    const result = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT chapter_id FROM pending_read_download_cleanup ORDER BY rowid');
    try {
      const ids: string[] = [];
      if (safeResultFirstRow(result)) {
        do { ids.push(safeResultString(result, 0)); } while (safeResultNextRow(result));
      }
      return ids;
    } finally { safeResultClose(result); }
  }

  async finishReadDownloadCleanup(chapterId: string): Promise<void> {
    const write = (): Promise<void> => this.writeQuery('DELETE FROM pending_read_download_cleanup WHERE chapter_id = ?', [chapterId]);
    await (this.writeTransaction ? write() : this.queueWrite(write));
  }

  async removeChapterDownloads(chapterId: string, managedDirectory: string, protection?: ReadDownloadProtection,
    pendingCleanup?: boolean): Promise<string[] | undefined> {
    return this.withWriteTransaction(async (transaction: relationalStore.Transaction): Promise<string[] | undefined> => {
      const active = await transaction.querySql(
        "SELECT 1 FROM download_task WHERE chapter_id = ? AND state IN ('queued', 'running') LIMIT 1", [chapterId]);
      let blocked: boolean;
      try { blocked = safeResultFirstRow(active); } finally { safeResultClose(active); }
      if (blocked) return undefined;
      if (protection) {
        const categories = await transaction.querySql(
          `SELECT COALESCE(mc.category_id, '0') AS category_id FROM chapter c
           LEFT JOIN manga_category mc ON mc.manga_id = c.manga_id
           WHERE c.id = ? AND c.is_read = 1 AND (? = 1 OR c.bookmark = 0)`,
          [chapterId, protection.allowBookmarked ? 1 : 0]);
        let permitted = false;
        try {
          permitted = safeResultFirstRow(categories);
          if (permitted) {
            do {
              if (protection.excludedCategories.includes(safeResultString(categories, 0))) {
                permitted = false;
                break;
              }
            } while (safeResultNextRow(categories));
          }
        } finally { safeResultClose(categories); }
        if (!permitted) return [];
      }
      const pages = readChapterPages(await transaction.querySql(CHAPTER_PAGES_SELECT, [chapterId]));
      let detachEligible = true;
      const retired: string[] = [];
      if (pendingCleanup) {
        const journal = await transaction.querySql(
          'SELECT retired_json, offset_slots, snapshot_json FROM pending_read_download_cleanup WHERE chapter_id = ?', [chapterId]);
        let current = false;
        try {
          current = safeResultFirstRow(journal) && !safeResultIsNull(journal, 1) && !safeResultIsNull(journal, 2) &&
            safeResultLong(journal, 1) === protection?.afterReadSlots;
          if (current) {
            detachEligible = safeResultString(journal, 2) === readCleanupSnapshot(pages);
            const paths = JSON.parse(safeResultString(journal, 0)) as string[];
            for (const uri of paths) {
              if (typeof uri === 'string' && uri.startsWith('file://') && isManagedDownloadPath(uri.substring(7), managedDirectory)) {
                retired.push(uri);
              }
            }
          }
        } finally { safeResultClose(journal); }
        if (!current) return [];
      }
      const detached = new Set<string>();
      for (const page of pages) {
        const uri = managedDownloadUri(page, managedDirectory);
        if (!detachEligible || uri === undefined) continue;
        const target = new relationalStore.RdbPredicates('page');
        target.equalTo('chapter_id', chapterId).equalTo('page_index', page.index).equalTo('local_uri', uri);
        if (await transaction.update({ local_uri: null }, target) !== 1) throw new Error('无法移除章节离线副本');
        detached.add(uri);
      }
      const unreferenced: string[] = [];
      if (detached.size > 0) {
        const chapter = new relationalStore.RdbPredicates('chapter');
        chapter.equalTo('id', chapterId);
        if (await transaction.update({ is_downloaded: 0, updated_at: Date.now() }, chapter) !== 1) {
          throw new Error('下载章节不存在');
        }
        const tasks = new relationalStore.RdbPredicates('download_task');
        tasks.equalTo('chapter_id', chapterId);
        await transaction.delete(tasks);
      }
      for (const uri of retired) detached.add(uri);
      for (const uri of detached) {
        const path = uri.substring(7);
        const refs = await transaction.querySql('SELECT 1 FROM page WHERE local_uri IN (?, ?) OR url IN (?, ?) LIMIT 1',
          [uri, path, uri, path]);
        try { if (!safeResultFirstRow(refs)) unreferenced.push(uri); } finally { safeResultClose(refs); }
      }
      if (pendingCleanup) {
        const pending = new relationalStore.RdbPredicates('pending_read_download_cleanup');
        pending.equalTo('chapter_id', chapterId);
        await transaction.update({ retired_json: JSON.stringify(unreferenced) }, pending);
      }
      return unreferenced;
    });
  }

  async updateDownloadTask(id: string, state: DownloadState, completedPages?: number, error?: string, totalPages?: number, expectedStates?: DownloadState[]): Promise<void> {
    const guard = expectedStates === undefined ? '' : ` AND state IN (${expectedStates.map(() => '?').join(',')})`;
    const write = (): Promise<void> => this.writeQuery(
      'UPDATE download_task SET state = ?, completed_pages = COALESCE(?, completed_pages), error = ?, total_pages = COALESCE(?, total_pages), updated_at = ? WHERE id = ?' + guard,
      [state, completedPages ?? null, error ?? null, totalPages ?? null, Date.now(), id, ...(expectedStates ?? [])]);
    await (this.writeTransaction ? write() : this.queueWrite(write));
  }

  async listCategories(): Promise<LibraryCategory[]> {
    const result: relationalStore.ResultSet = await this.readQuery(
      'SELECT id, name, sort_order, backup_order, flags FROM category ORDER BY sort_order ASC, id ASC'
    );
    try {
      const rows: LibraryCategory[] = [];
      if (!safeResultFirstRow(result)) return rows;
      do {
        rows.push({
          id: valueAsString(result, 'id'),
          name: valueAsString(result, 'name'),
          sortOrder: valueAsNumber(result, 'sort_order'),
          backupOrder: valueAsString(result, 'backup_order'),
          flags: valueAsString(result, 'flags')
        });
      } while (safeResultNextRow(result));
      return rows;
    } finally { safeResultClose(result); }
  }

  async saveCategory(category: LibraryCategory): Promise<void> {
    const values: ValuesBucket = {
      id: category.id,
      name: category.name,
      sort_order: category.sortOrder,
      backup_order: category.backupOrder,
      flags: category.flags,
      updated_at: Date.now()
    };
    // Preserve existing manga_category links when merging a category by name.
    const store = this.writeTransaction ?? this.database.getRdbStore();
    const updated: number = await safeRdbUpdate(store, 'category', values, 'id', category.id);
    if (updated === 0) await safeRdbInsert(store, 'category', values);
  }

  async saveCategoryOrder(ids: string[]): Promise<void> {
    const transaction = await safeRdbCreateTransaction(this.database.getRdbStore());
    try {
      for (let index = 0; index < ids.length; index++) {
        const category = new relationalStore.RdbPredicates('category');
        category.equalTo('id', ids[index]);
        if (await transaction.update({ sort_order: index }, category) !== 1) {
          throw new Error('分类列表已变化');
        }
      }
      await transaction.commit();
    } catch (error) {
      try { await transaction.rollback(); } catch (_) {}
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  async removeCategory(categoryId: string): Promise<void> {
    const transaction = await safeRdbCreateTransaction(this.database.getRdbStore());
    try {
      const links = new relationalStore.RdbPredicates('manga_category');
      links.equalTo('category_id', categoryId);
      await transaction.delete(links);
      const category = new relationalStore.RdbPredicates('category');
      category.equalTo('id', categoryId);
      await transaction.delete(category);
      await transaction.commit();
    } catch (error) {
      try { await transaction.rollback(); } catch (_) {}
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  async listMangaCategories(): Promise<Map<string, string[]>> {
    const result = await this.readQuery('SELECT manga_id, category_id FROM manga_category');
    try {
      const links = new Map<string, string[]>();
      if (!safeResultFirstRow(result)) return links;
      do {
        const mangaId = safeResultString(result, 0);
        const ids = links.get(mangaId) ?? [];
        ids.push(safeResultString(result, 1));
        links.set(mangaId, ids);
      } while (safeResultNextRow(result));
      return links;
    } finally { safeResultClose(result); }
  }

  async listMangaCategoryIds(mangaId: string): Promise<string[]> {
    const result: relationalStore.ResultSet = await this.readQuery(
      'SELECT category_id FROM manga_category WHERE manga_id = ?', [mangaId]
    );
    try {
      const rows: string[] = [];
      if (!safeResultFirstRow(result)) return rows;
      do {
        rows.push(safeResultString(result, safeResultColumnIndex(result, 'category_id')));
      } while (safeResultNextRow(result));
      return rows;
    } finally { safeResultClose(result); }
  }

  async setMangaCategories(mangaId: string, categoryIds: string[]): Promise<void> {
    await this.withWriteTransaction(async (transaction: relationalStore.Transaction): Promise<void> => {
      await transaction.execute('DELETE FROM manga_category WHERE manga_id = ?', [mangaId]);
      for (const categoryId of categoryIds) {
        await transaction.execute('INSERT OR IGNORE INTO manga_category (manga_id, category_id) VALUES (?, ?)', [mangaId, categoryId]);
      }
    });
  }

  async setMangaCategoryMembership(mangaId: string, categoryId: string, selected: boolean): Promise<void> {
    await safeRdbExec(this.database.getRdbStore(), selected
      ? 'INSERT OR IGNORE INTO manga_category (manga_id, category_id) VALUES (?, ?)'
      : 'DELETE FROM manga_category WHERE manga_id = ? AND category_id = ?', [mangaId, categoryId]);
  }

  async addMangaToCategory(mangaIds: string[], categoryId: string): Promise<void> {
    await this.withWriteTransaction(async (transaction: relationalStore.Transaction) => {
      for (const mangaId of mangaIds) {
        await transaction.execute(
          'INSERT OR IGNORE INTO manga_category (manga_id, category_id) ' +
          'SELECT manga.id, category.id FROM manga, category WHERE manga.id = ? AND manga.favorite = 1 AND category.id = ?',
          [mangaId, categoryId]);
      }
    });
  }

  async categoryCounts(): Promise<Map<string, number>> {
    const result: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT category_id, COUNT(*) AS c FROM manga_category GROUP BY category_id'
    );
    try {
      const counts: Map<string, number> = new Map();
      if (!safeResultFirstRow(result)) return counts;
      do {
        counts.set(valueAsString(result, 'category_id'), valueAsNumber(result, 'c'));
      } while (safeResultNextRow(result));
      return counts;
    } finally { safeResultClose(result); }
  }

  async getLatestRunningRestoreSession(): Promise<RestoreSession | undefined> {
    const result: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(),
      "SELECT id, file_name, staged_path, total_manga, done_manga, failed_manga, state, created_at, updated_at FROM restore_session WHERE state = 'running' ORDER BY updated_at DESC, id ASC LIMIT 1"
    );
    try {
      return safeResultFirstRow(result) ? this.readSession(result) : undefined;
    } finally { safeResultClose(result); }
  }

  async getRestoreSession(sessionId: string): Promise<RestoreSession | undefined> {
    const result: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT id, file_name, staged_path, total_manga, done_manga, failed_manga, state, created_at, updated_at FROM restore_session WHERE id = ?',
      [sessionId]
    );
    try {
      if (!safeResultFirstRow(result)) return undefined;
      return this.readSession(result);
    } finally { safeResultClose(result); }
  }

  private readSession(result: relationalStore.ResultSet): RestoreSession {
    const state: string = valueAsString(result, 'state');
    let parsed: RestoreSessionState = 'running';
    if (state === 'completed') parsed = 'completed';
    else if (state === 'abandoned') parsed = 'abandoned';
    const session: RestoreSession = {
      id: valueAsString(result, 'id'),
      fileName: valueAsString(result, 'file_name'),
      stagedPath: valueAsString(result, 'staged_path'),
      totalManga: valueAsNumber(result, 'total_manga'),
      doneManga: valueAsNumber(result, 'done_manga'),
      failedManga: valueAsNumber(result, 'failed_manga'),
      state: parsed,
      createdAt: valueAsNumber(result, 'created_at'),
      updatedAt: valueAsNumber(result, 'updated_at')
    };
    return session;
  }

  async saveRestoreSession(session: RestoreSession): Promise<void> {
    const values: ValuesBucket = {
      id: session.id,
      file_name: session.fileName,
      staged_path: session.stagedPath,
      total_manga: session.totalManga,
      done_manga: session.doneManga,
      failed_manga: session.failedManga,
      state: session.state,
      created_at: session.createdAt,
      updated_at: session.updatedAt
    };
    // REPLACE would delete the session's restore_entry journal via its FK.
    const store = this.writeTransaction ?? this.database.getRdbStore();
    const updated: number = await safeRdbUpdate(store, 'restore_session', values, 'id', session.id);
    if (updated === 0) await safeRdbInsert(store, 'restore_session', values);
  }

  async listRestoreEntries(sessionId: string): Promise<RestoreEntry[]> {
    const result: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT session_id, manga_id, ok, message FROM restore_entry WHERE session_id = ?', [sessionId]
    );
    try {
      const rows: RestoreEntry[] = [];
      if (!safeResultFirstRow(result)) return rows;
      do {
        rows.push({
          sessionId: valueAsString(result, 'session_id'),
          mangaId: valueAsString(result, 'manga_id'),
          ok: valueAsNumber(result, 'ok') !== 0,
          message: valueAsString(result, 'message')
        });
      } while (safeResultNextRow(result));
      return rows;
    } finally { safeResultClose(result); }
  }

  async saveRestoreEntry(entry: RestoreEntry): Promise<void> {
    const values: ValuesBucket = {
      session_id: entry.sessionId,
      manga_id: entry.mangaId,
      ok: entry.ok ? 1 : 0,
      message: entry.message
    };
    await safeRdbInsert(this.writeTransaction ?? this.database.getRdbStore(), 'restore_entry', values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async clearRestoreSession(sessionId: string): Promise<void> {
    await this.withWriteTransaction((transaction: relationalStore.Transaction): Promise<void> =>
      this.deleteRestoreJournal(transaction, sessionId));
  }

  private async deleteRestoreJournal(transaction: relationalStore.Transaction, sessionId: string): Promise<void> {
    await safeTransactionExec(transaction, 'DELETE FROM restore_entry WHERE session_id = ?', [sessionId]);
    await safeTransactionExec(transaction, 'DELETE FROM restore_session WHERE id = ?', [sessionId]);
  }

  async pruneRestoreSessions(keepIds: string[], maxAgeMs: number, onPruned?: (session: RestoreSession) => void): Promise<string[]> {
    // A negative retention window would push the cutoff into the future and
    // delete sessions that are only seconds old, so clamp it to zero.
    const cutoff: number = Date.now() - Math.max(0, maxAgeMs);
    return this.withWriteTransaction(async (transaction: relationalStore.Transaction): Promise<string[]> => {
      const result = await transaction.querySql(
        "SELECT id, file_name, staged_path, total_manga, done_manga, failed_manga, state, created_at, updated_at FROM restore_session WHERE state = 'completed' AND updated_at < ? ORDER BY updated_at",
        [cutoff]
      );
      const expired: RestoreSession[] = [];
      try {
        if (!safeResultFirstRow(result)) return [];
        do {
          expired.push(this.readSession(result));
        } while (safeResultNextRow(result));
      } finally { safeResultClose(result); }

      const pruned: string[] = [];
      for (const session of expired) {
        if (keepIds.includes(session.id)) continue;
        if (onPruned !== undefined) onPruned(session);
        await this.deleteRestoreJournal(transaction, session.id);
        pruned.push(session.id);
      }
      return pruned;
    });
  }

  async listSourceMappings(): Promise<SourceMapping[]> {
    const result: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT original_source_id, declared_name, mapped_source_id, mapped_name, updated_at FROM source_mapping ORDER BY original_source_id'
    );
    try {
      const rows: SourceMapping[] = [];
      if (!safeResultFirstRow(result)) return rows;
      do {
        rows.push({
          originalSourceId: valueAsString(result, 'original_source_id'),
          declaredName: valueAsString(result, 'declared_name'),
          mappedSourceId: valueAsString(result, 'mapped_source_id'),
          mappedName: valueAsString(result, 'mapped_name'),
          updatedAt: valueAsNumber(result, 'updated_at')
        });
      } while (safeResultNextRow(result));
      return rows;
    } finally { safeResultClose(result); }
  }

  async getSourceMapping(originalSourceId: string): Promise<SourceMapping | undefined> {
    const result: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT original_source_id, declared_name, mapped_source_id, mapped_name, updated_at FROM source_mapping WHERE original_source_id = ?',
      [originalSourceId]
    );
    try {
      if (!safeResultFirstRow(result)) return undefined;
      return {
        originalSourceId: valueAsString(result, 'original_source_id'),
        declaredName: valueAsString(result, 'declared_name'),
        mappedSourceId: valueAsString(result, 'mapped_source_id'),
        mappedName: valueAsString(result, 'mapped_name'),
        updatedAt: valueAsNumber(result, 'updated_at')
      };
    } finally { safeResultClose(result); }
  }

  async saveSourceMapping(mapping: SourceMapping): Promise<void> {
    const values: ValuesBucket = {
      original_source_id: mapping.originalSourceId,
      declared_name: mapping.declaredName,
      mapped_source_id: mapping.mappedSourceId,
      mapped_name: mapping.mappedName,
      updated_at: mapping.updatedAt
    };
    await safeRdbInsert(this.database.getRdbStore(), 'source_mapping', values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async removeSourceMapping(originalSourceId: string): Promise<void> {
    await safeRdbExec(this.database.getRdbStore(), 'DELETE FROM source_mapping WHERE original_source_id = ?', [originalSourceId]);
  }

}


export class ArkDataDownloadRepository {
  private readonly database: MihonDatabase;
  constructor(database: MihonDatabase) { this.database = database; }

  async listDownloadTasks(): Promise<DownloadTask[]> {
    const result: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(), 'SELECT id, manga_id, chapter_id, manga_title, chapter_name, state, completed_pages, total_pages, error, updated_at FROM download_task ORDER BY updated_at DESC');
    try {
      const rows: DownloadTask[] = [];
      if (!safeResultFirstRow(result)) return rows;
      do {
        const errorIndex: number = safeResultColumnIndex(result, 'error');
        rows.push({ id: safeResultString(result, safeResultColumnIndex(result, 'id')), mangaId: safeResultString(result, safeResultColumnIndex(result, 'manga_id')), chapterId: safeResultString(result, safeResultColumnIndex(result, 'chapter_id')), mangaTitle: safeResultString(result, safeResultColumnIndex(result, 'manga_title')), chapterName: safeResultString(result, safeResultColumnIndex(result, 'chapter_name')), state: safeResultString(result, safeResultColumnIndex(result, 'state')) as DownloadState, completedPages: safeResultLong(result, safeResultColumnIndex(result, 'completed_pages')), totalPages: safeResultLong(result, safeResultColumnIndex(result, 'total_pages')), error: safeResultIsNull(result, errorIndex) ? undefined : safeResultString(result, errorIndex), updatedAt: safeResultLong(result, safeResultColumnIndex(result, 'updated_at')) });
      } while (safeResultNextRow(result));
      return rows;
    } finally { safeResultClose(result); }
  }

  async saveDownloadTask(task: DownloadTask): Promise<void> {
    const values: ValuesBucket = { id: task.id, manga_id: task.mangaId, chapter_id: task.chapterId, manga_title: task.mangaTitle, chapter_name: task.chapterName, state: task.state, completed_pages: task.completedPages, total_pages: task.totalPages, error: task.error ?? null, updated_at: task.updatedAt };
    await safeRdbInsert(this.database.getRdbStore(), 'download_task', values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async updateDownloadTask(id: string, state: DownloadState, completedPages: number = 0, error?: string, totalPages?: number): Promise<void> {
    await safeRdbExec(this.database.getRdbStore(),
      'UPDATE download_task SET state = ?, completed_pages = ?, error = ?, total_pages = COALESCE(?, total_pages), updated_at = ? WHERE id = ?',
      [state, completedPages, error ?? null, totalPages ?? null, Date.now(), id]);
  }
}

export class ArkDataSourceCatalog implements SourceCatalog {
  private readonly database: MihonDatabase;
  private readonly onRuleChanged?: (sourceId: string) => void;

  constructor(database: MihonDatabase, onRuleChanged?: (sourceId: string) => void) {
    this.database = database;
    this.onRuleChanged = onRuleChanged;
  }

  async removeImportedLegado(sourceId: string): Promise<boolean> {
    const transaction: relationalStore.Transaction = await safeRdbCreateTransaction(this.database.getRdbStore());
    try {
      const result = await transaction.querySql(
        "SELECT 1 FROM source_catalog c JOIN source_rule r ON r.source_id = c.source_id WHERE c.source_id = ? AND c.kind = 'legado' AND c.extension_id = ? AND NOT EXISTS (SELECT 1 FROM extension_publisher_binding b WHERE b.extension_id = c.extension_id)",
        [sourceId, `legado-${sourceId}`]);
      let imported: boolean;
      try { imported = safeResultFirstRow(result); } finally { safeResultClose(result); }
      if (!imported) {
        await transaction.rollback();
        return false;
      }
      const rules = new relationalStore.RdbPredicates('source_rule').equalTo('source_id', sourceId);
      const catalog = new relationalStore.RdbPredicates('source_catalog').equalTo('source_id', sourceId);
      if (await transaction.delete(rules) !== 1 || await transaction.delete(catalog) !== 1) {
        throw new Error('无法移除导入书源');
      }
      await transaction.commit();
      return true;
    } catch (error) {
      try { await transaction.rollback(); } catch (_) { /* The SDK may have closed the transaction. */ }
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  async list(enabledOnly: boolean = false): Promise<SourceCatalogEntry[]> {
    const sql: string = enabledOnly
      ? 'SELECT source_id, extension_id, name, lang, kind, version, enabled, capabilities_json, icon_url FROM source_catalog WHERE enabled = 1 AND extension_id NOT IN (SELECT extension_id FROM extension_publisher_binding WHERE active = 0) ORDER BY name COLLATE NOCASE'
      : 'SELECT source_id, extension_id, name, lang, kind, version, enabled, capabilities_json, icon_url FROM source_catalog WHERE extension_id NOT IN (SELECT extension_id FROM extension_publisher_binding WHERE active = 0) ORDER BY name COLLATE NOCASE';
    return readSourceCatalog(await safeRdbQuery(this.database.getRdbStore(), sql));
  }

  async register(entry: SourceCatalogEntry): Promise<void> {
    const existing: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT enabled, icon_url FROM source_catalog WHERE source_id = ?', [entry.sourceId]
    );
    let enabled: boolean = entry.enabled;
    let preservedIcon: string | undefined = undefined;
    try {
      if (safeResultFirstRow(existing)) {
        enabled = valueAsNumber(existing, 'enabled') !== 0;
        preservedIcon = valueAsOptionalString(existing, 'icon_url');
      }
    } finally {
      safeResultClose(existing);
    }
    const values: ValuesBucket = {
      source_id: entry.sourceId,
      extension_id: entry.extensionId,
      name: entry.name,
      lang: entry.lang,
      kind: entry.kind,
      version: entry.version,
      enabled: enabled ? 1 : 0,
      capabilities_json: JSON.stringify(entry.capabilities),
      icon_url: entry.iconUrl ?? preservedIcon ?? null,
      updated_at: Date.now()
    };
    await safeRdbInsert(this.database.getRdbStore(), 'source_catalog', values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async updateIconUrl(sourceId: string, iconUrl: string): Promise<void> {
    await safeRdbExec(this.database.getRdbStore(),
      'UPDATE source_catalog SET icon_url = ? WHERE source_id = ? AND (icon_url IS NULL OR icon_url != ?)',
      [iconUrl, sourceId, iconUrl]
    );
  }

  async setEnabled(sourceId: string, enabled: boolean): Promise<void> {
    await this.setSourcesEnabled([sourceId], enabled);
  }

  async setSourcesEnabled(sourceIds: string[], enabled: boolean): Promise<void> {
    if (sourceIds.length === 0) return;
    const placeholders = sourceIds.map((): string => '?').join(',');
    await safeRdbExec(this.database.getRdbStore(),
      `UPDATE source_catalog SET enabled = ?, updated_at = ? WHERE source_id IN (${placeholders}) AND extension_id NOT IN ` +
      '(SELECT extension_id FROM extension_publisher_binding WHERE active = 0)', [enabled ? 1 : 0, Date.now(), ...sourceIds]);
    for (const sourceId of sourceIds) this.onRuleChanged?.(sourceId);
  }

  async installRepoRule(entry: SourceCatalogEntry, rule: StoredLegadoSource, identity?: KazumiRuleIdentity): Promise<void> {
    await this.writeRule(entry, rule, false, identity);
  }

  async installImportedLegado(entry: SourceCatalogEntry, rule: StoredLegadoSource): Promise<void> {
    await this.writeRule(entry, rule, true);
    this.onRuleChanged?.(entry.sourceId);
  }

  private async writeRule(entry: SourceCatalogEntry, rule: StoredLegadoSource, importing: boolean,
    identity?: KazumiRuleIdentity): Promise<void> {
    const transaction: relationalStore.Transaction = await safeRdbCreateTransaction(this.database.getRdbStore());
    try {
      const boundResult = await transaction.querySql(
        'SELECT 1 FROM extension_publisher_binding b LEFT JOIN source_catalog c ON c.extension_id = b.extension_id WHERE b.extension_id = ? OR c.source_id = ?',
        [entry.extensionId, entry.sourceId]
      );
      let boundConflict: boolean;
      try { boundConflict = safeResultFirstRow(boundResult); } finally { safeResultClose(boundResult); }
      if (boundConflict) {
        throw new Error('该来源标识已被已签名来源占用，无法覆盖安装');
      }
      if (importing) {
        const repositoryRule = await transaction.querySql(
          "SELECT 1 FROM source_rule WHERE source_id = ? AND repo_url IS NOT NULL AND repo_url <> ''", [entry.sourceId]);
        let repositoryOwned: boolean;
        try { repositoryOwned = safeResultFirstRow(repositoryRule); } finally { safeResultClose(repositoryRule); }
        if (repositoryOwned) throw new Error('该图源由规则仓库管理，请在规则仓库更新');
        const reserved = await transaction.querySql(
          'SELECT 1 FROM kazumi_rule_identity WHERE source_id = ? AND (rule_id <> ? OR base_url <> ? OR lower(lang) <> lower(?))',
          [entry.sourceId, rule.remoteRuleId ?? '', rule.baseUrl, entry.lang]);
        let otherSite: boolean;
        try { otherSite = safeResultFirstRow(reserved); } finally { safeResultClose(reserved); }
        if (otherSite) throw new Error('该图源编号仍关联另一仓库图源');
      }
      let enabled: boolean = entry.enabled;
      let iconUrl: string | undefined = entry.iconUrl;
      const existingResult = await transaction.querySql(
        'SELECT enabled, extension_id, icon_url FROM source_catalog WHERE source_id = ?',
        [entry.sourceId]
      );
      try {
        if (safeResultFirstRow(existingResult)) {
          if (importing && valueAsString(existingResult, 'extension_id') !== entry.extensionId) {
            throw new Error('该图源由规则仓库或扩展管理，请在原入口更新');
          }
          enabled = valueAsNumber(existingResult, 'enabled') !== 0;
          if (importing) iconUrl = iconUrl ?? valueAsOptionalString(existingResult, 'icon_url');
        }
      } finally {
        safeResultClose(existingResult);
      }
      if (!importing && rule.repoUrl && rule.remoteRuleId) {
        await this.rememberFormerRuleOrigins(transaction, rule, identity);
      }
      await transaction.delete(new relationalStore.RdbPredicates('source_rule').equalTo('source_id', entry.sourceId));
      await transaction.delete(new relationalStore.RdbPredicates('source_catalog').equalTo('source_id', entry.sourceId));
      const ruleValues: ValuesBucket = {
        source_id: rule.sourceId,
        name: rule.name,
        base_url: rule.baseUrl,
        rules_json: rule.rulesJson,
        revision: util.generateRandomUUID(),
        uses_script: rule.usesScript ? 1 : 0,
        updated_at: rule.updatedAt,
        repo_url: rule.repoUrl ?? null,
        remote_rule_id: rule.remoteRuleId ?? null,
        version: rule.version ?? null,
        version_code: rule.versionCode ?? null,
        schema_type: rule.schemaType ?? null
      };
      if (await transaction.insert('source_rule', ruleValues) < 0) {
        throw new Error('写入图源规则失败');
      }
      const catalogValues: ValuesBucket = {
        source_id: entry.sourceId,
        extension_id: entry.extensionId,
        name: entry.name,
        lang: entry.lang,
        kind: entry.kind,
        version: entry.version,
        enabled: enabled ? 1 : 0,
        capabilities_json: JSON.stringify(entry.capabilities),
        icon_url: iconUrl ?? null,
        updated_at: Date.now()
      };
      if (await transaction.insert('source_catalog', catalogValues) < 0) {
        throw new Error('登记图源目录失败');
      }
      if (identity) {
        await transaction.execute('DELETE FROM kazumi_rule_identity WHERE source_id = ? ' +
          'AND (rule_id <> ? OR base_url <> ? OR lower(lang) <> lower(?))',
          [identity.sourceId, identity.ruleId, identity.baseUrl, identity.lang]);
        await transaction.execute('INSERT OR REPLACE INTO kazumi_rule_identity ' +
          '(repo_url, rule_id, lang, base_url, source_id) VALUES (?, ?, ?, ?, ?)',
          [identity.repoUrl, identity.ruleId, identity.lang, identity.baseUrl, identity.sourceId]);
      }
      await transaction.commit();
    } catch (error) {
      try { await transaction.rollback(); } catch (_) { /* The SDK may have closed the transaction. */ }
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  private async rememberFormerRuleOrigins(transaction: relationalStore.Transaction, rule: StoredLegadoSource,
    identity?: KazumiRuleIdentity): Promise<void> {
    let current: string;
    try { current = url.URL.parseURL(rule.baseUrl).origin; }
    catch (_) { throw new Error('图源地址无效，无法更新规则'); }
    const previous = await safeRdbQuery(transaction,
      'SELECT base_url FROM source_rule WHERE source_id = ? AND repo_url = ? AND remote_rule_id = ? ' +
      'UNION SELECT base_url FROM kazumi_rule_identity WHERE source_id = ? AND repo_url = ? AND rule_id = ?',
      [rule.sourceId, rule.repoUrl ?? '', rule.remoteRuleId ?? '', identity?.sourceId ?? '',
        identity?.repoUrl ?? '', identity?.ruleId ?? '']);
    const former: string[] = [];
    try {
      if (safeResultFirstRow(previous)) {
        do {
          const baseUrl = safeResultString(previous, 0);
          try {
            const address = url.URL.parseURL(baseUrl);
            if (address.origin !== current && !address.username && !address.password &&
              (address.protocol === 'https:' || address.protocol === 'http:')) former.push(address.origin);
          } catch (_) {}
        } while (safeResultNextRow(previous));
      }
    } finally { safeResultClose(previous); }
    for (const origin of former) {
      await safeTransactionExec(transaction, 'INSERT OR IGNORE INTO repo_rule_former_origin (source_id, origin) VALUES (?, ?)',
        [rule.sourceId, origin]);
    }
  }

  async uninstallRepoRule(sourceId: string): Promise<boolean> {
    const transaction: relationalStore.Transaction = await safeRdbCreateTransaction(this.database.getRdbStore());
    try {
      const checkResult = await transaction.querySql(
        'SELECT 1 FROM source_catalog c WHERE c.source_id = ? AND NOT EXISTS (SELECT 1 FROM extension_publisher_binding b WHERE b.extension_id = c.extension_id)',
        [sourceId]
      );
      let removable: boolean;
      try { removable = safeResultFirstRow(checkResult); } finally { safeResultClose(checkResult); }
      if (!removable) {
        await transaction.rollback();
        return false;
      }
      await transaction.delete(new relationalStore.RdbPredicates('source_rule').equalTo('source_id', sourceId));
      await transaction.delete(new relationalStore.RdbPredicates('source_catalog').equalTo('source_id', sourceId));
      await transaction.commit();
      return true;
    } catch (error) {
      try { await transaction.rollback(); } catch (_) { /* The SDK may have closed the transaction. */ }
      throw error instanceof Error ? error : new Error(String(error));
    }
  }
}

export class ArkDataLegadoRuleStore implements LegadoRuleStore {
  private readonly database: MihonDatabase;

  constructor(database: MihonDatabase) {
    this.database = database;
  }

  async get(sourceId: string): Promise<LegadoComicSource | undefined> {
    const result: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT rules_json FROM source_rule WHERE source_id = ?', [sourceId]
    );
    try {
      if (!safeResultFirstRow(result)) return undefined;
      return parseLegadoRules(valueAsString(result, 'rules_json'));
    } finally {
      safeResultClose(result);
    }
  }

  async getActiveRule(sourceId: string): Promise<ActiveLegadoRule | undefined> {
    const result = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT r.rules_json, (SELECT json_group_array(o.origin) FROM repo_rule_former_origin o ' +
      "WHERE o.source_id = r.source_id AND r.repo_url <> '') AS former_origins, c.enabled, r.revision " +
      'FROM source_rule r JOIN source_catalog c ON c.source_id = r.source_id ' +
      "WHERE r.source_id = ? AND c.kind = 'legado' AND c.extension_id NOT IN " +
      '(SELECT extension_id FROM extension_publisher_binding WHERE active = 0)',
      [sourceId]);
    try {
      if (!safeResultFirstRow(result)) return undefined;
      const rule = parseLegadoRules(safeResultString(result, 0));
      return rule ? { rule, formerOrigins: JSON.parse(safeResultString(result, 1)) as string[],
        enabled: safeResultLong(result, 2) === 1, revision: safeResultString(result, 3) } : undefined;
    } finally { safeResultClose(result); }
  }

  async list(): Promise<StoredLegadoSource[]> {
    const result: relationalStore.ResultSet = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT source_id, name, base_url, rules_json, uses_script, updated_at, repo_url, remote_rule_id, version, version_code, schema_type FROM source_rule ORDER BY name COLLATE NOCASE'
    );
    try {
      const rows: StoredLegadoSource[] = [];
      if (!safeResultFirstRow(result)) return rows;
      do {
        const repoUrl = valueAsOptionalString(result, 'repo_url');
        const remoteRuleId = valueAsOptionalString(result, 'remote_rule_id');
        const version = valueAsOptionalString(result, 'version');
        const versionCode = valueAsOptionalNumber(result, 'version_code');
        const schemaRaw = valueAsOptionalString(result, 'schema_type');
        const schemaType: 'kazumi-comic-v1' | 'legado-v3' | undefined =
          schemaRaw === 'kazumi-comic-v1' || schemaRaw === 'legado-v3' ? schemaRaw : undefined;
        if (repoUrl === undefined && remoteRuleId === undefined && version === undefined &&
          versionCode === undefined && schemaType === undefined) {
          rows.push({
            sourceId: valueAsString(result, 'source_id'),
            name: valueAsString(result, 'name'),
            baseUrl: valueAsString(result, 'base_url'),
            rulesJson: valueAsString(result, 'rules_json'),
            usesScript: valueAsNumber(result, 'uses_script') !== 0,
            updatedAt: valueAsNumber(result, 'updated_at')
          });
        } else {
          rows.push({
            sourceId: valueAsString(result, 'source_id'),
            name: valueAsString(result, 'name'),
            baseUrl: valueAsString(result, 'base_url'),
            rulesJson: valueAsString(result, 'rules_json'),
            usesScript: valueAsNumber(result, 'uses_script') !== 0,
            updatedAt: valueAsNumber(result, 'updated_at'),
            repoUrl,
            remoteRuleId,
            version,
            versionCode,
            schemaType
          });
        }
      } while (safeResultNextRow(result));
      return rows;
    } finally {
      safeResultClose(result);
    }
  }

  async save(record: StoredLegadoSource): Promise<void> {
    const values: ValuesBucket = {
      source_id: record.sourceId,
      name: record.name,
      base_url: record.baseUrl,
      rules_json: record.rulesJson,
      revision: util.generateRandomUUID(),
      uses_script: record.usesScript ? 1 : 0,
      updated_at: record.updatedAt,
      repo_url: record.repoUrl ?? null,
      remote_rule_id: record.remoteRuleId ?? null,
      version: record.version ?? null,
      version_code: record.versionCode ?? null,
      schema_type: record.schemaType ?? null
    };
    await safeRdbInsert(this.database.getRdbStore(), 'source_rule', values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async remove(sourceId: string): Promise<void> {
    await safeRdbExec(this.database.getRdbStore(), 'DELETE FROM source_rule WHERE source_id = ?', [sourceId]);
  }
}

export class ArkDataRuleRepositoryStore implements RuleRepositoryStore {
  private readonly database: MihonDatabase;

  constructor(database: MihonDatabase) {
    this.database = database;
  }

  async listKazumiRuleIdentities(): Promise<KazumiRuleIdentity[]> {
    const result = await safeRdbQuery(this.database.getRdbStore(),
      'SELECT repo_url, rule_id, lang, base_url, source_id FROM kazumi_rule_identity');
    try {
      const identities: KazumiRuleIdentity[] = [];
      if (!safeResultFirstRow(result)) return identities;
      do {
        identities.push({repoUrl: safeResultString(result, 0), ruleId: safeResultString(result, 1),
          lang: safeResultString(result, 2), baseUrl: safeResultString(result, 3), sourceId: safeResultString(result, 4)});
      } while (safeResultNextRow(result));
      return identities;
    } finally { safeResultClose(result); }
  }

  async hasLegacyBooksForOrigin(sourceId: string, origin: string): Promise<boolean> {
    const result = await safeRdbQueryByStep(this.database.getRdbStore(), 'SELECT id FROM manga WHERE source_id = ?', [sourceId]);
    try {
      if (!safeResultNextRow(result)) return false;
      const prefix = sourceId + ':';
      do {
        const id = safeResultString(result, 0);
        try {
          if (!id.startsWith(prefix) || url.URL.parseURL(id.substring(prefix.length)).origin !== origin) return false;
        } catch (_) { return false; }
      } while (safeResultNextRow(result));
      return true;
    } finally { safeResultClose(result); }
  }

  async listRepositories(): Promise<RuleRepositoryRecord[]> {
    const result: relationalStore.ResultSet = await safeRdbQueryByStep(this.database.getRdbStore(),
      'SELECT url, name, enabled, last_synced_at, last_error, cached_index_json FROM rule_repository ORDER BY name COLLATE NOCASE, url'
    );
    try {
      const rows: RuleRepositoryRecord[] = [];
      if (!safeResultFirstRow(result)) return rows;
      do {
        rows.push({
          url: valueAsString(result, 'url'),
          name: valueAsString(result, 'name'),
          enabled: valueAsNumber(result, 'enabled') !== 0,
          lastSyncedAt: valueAsNumber(result, 'last_synced_at'),
          lastError: valueAsOptionalString(result, 'last_error'),
          cachedIndexJson: valueAsOptionalString(result, 'cached_index_json')
        });
      } while (safeResultNextRow(result));
      return rows;
    } finally {
      safeResultClose(result);
    }
  }

  async getRepository(url: string): Promise<RuleRepositoryRecord | undefined> {
    const result: relationalStore.ResultSet = await safeRdbQueryByStep(this.database.getRdbStore(),
      'SELECT url, name, enabled, last_synced_at, last_error, cached_index_json FROM rule_repository WHERE url = ?',
      [url]
    );
    try {
      if (!safeResultFirstRow(result)) return undefined;
      return {
        url: valueAsString(result, 'url'),
        name: valueAsString(result, 'name'),
        enabled: valueAsNumber(result, 'enabled') !== 0,
        lastSyncedAt: valueAsNumber(result, 'last_synced_at'),
        lastError: valueAsOptionalString(result, 'last_error'),
        cachedIndexJson: valueAsOptionalString(result, 'cached_index_json')
      };
    } finally {
      safeResultClose(result);
    }
  }

  async saveRepository(record: RuleRepositoryRecord): Promise<void> {
    await safeRdbExec(this.database.getRdbStore(), `
      INSERT INTO rule_repository (url, name, enabled, last_synced_at, last_error, cached_index_json)
      VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT(url) DO UPDATE SET name = excluded.name, enabled = excluded.enabled,
        last_synced_at = excluded.last_synced_at, last_error = excluded.last_error,
        cached_index_json = excluded.cached_index_json
    `, [record.url, record.name, record.enabled ? 1 : 0, record.lastSyncedAt,
      record.lastError ?? null, record.cachedIndexJson ?? null]);
  }

  async removeRepository(url: string): Promise<void> {
    await safeRdbExec(this.database.getRdbStore(), 'DELETE FROM rule_repository WHERE url = ?', [url]);
  }

  async listDetectedRuleFormats(repoUrl?: string): Promise<DetectedRuleFormats[]> {
    let query = 'SELECT repo_url, rule_id, payload_key, content_format, image_format FROM repo_rule_detected_formats';
    if (repoUrl !== undefined) query += ' WHERE repo_url = ?';
    const result = await safeRdbQueryByStep(this.database.getRdbStore(), query, repoUrl === undefined ? [] : [repoUrl]);
    try {
      const rows: DetectedRuleFormats[] = [];
      while (safeResultNextRow(result)) {
        rows.push({
          repoUrl: safeResultString(result, 0),
          ruleId: safeResultString(result, 1),
          payloadKey: safeResultString(result, 2),
          formats: { contentFormat: valueAsOptionalString(result, 'content_format'),
            imageFormat: valueAsOptionalString(result, 'image_format') }
        });
      }
      return rows;
    } finally { safeResultClose(result); }
  }

  async saveDetectedRuleFormats(record: DetectedRuleFormats): Promise<void> {
    const values: ValuesBucket = {
      repo_url: record.repoUrl,
      rule_id: record.ruleId,
      payload_key: record.payloadKey,
      content_format: record.formats.contentFormat ?? null,
      image_format: record.formats.imageFormat ?? null
    };
    await safeRdbInsert(this.database.getRdbStore(), 'repo_rule_detected_formats', values,
      relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }
}

function parseLegadoRules(json: string): LegadoComicSource | undefined {
  try {
    return JSON.parse(json) as LegadoComicSource;
  } catch (error) {
    console.error(`书源规则解析失败：${error instanceof Error ? error.message : String(error)}`);
    return undefined;
  }
}
