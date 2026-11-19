import http from '@ohos.net.http';
import fs from '@ohos.file.fs';
import statvfs from '@ohos.file.statvfs';
import relationalStore from '@ohos.data.relationalStore';

export async function safeRdbOpen(context: import('@kit.AbilityKit').Context, config: relationalStore.StoreConfig): Promise<relationalStore.RdbStore> {
  try { return await relationalStore.getRdbStore(context, config); }
  catch (error) { throw new Error(`RDB open failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export async function safeRdbExec(store: relationalStore.RdbStore, sql: string, args?: Array<relationalStore.ValueType>): Promise<void> {
  try { await store.executeSql(sql, args); }
  catch (error) { throw new Error(`RDB execute failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export async function safeRdbInsert(store: relationalStore.RdbStore, table: string, values: relationalStore.ValuesBucket, conflict?: relationalStore.ConflictResolution): Promise<number> {
  try { return conflict === undefined ? await store.insert(table, values) : await store.insert(table, values, conflict); }
  catch (error) { throw new Error(`RDB insert failed: ${error instanceof Error ? error.message : String(error)}`); }
}

/**
 * Updates rows and reports how many matched.
 *
 * The count matters: callers use `updated === 0` to decide whether an insert is
 * needed, which is how `saveManga` avoids ON_CONFLICT_REPLACE (SQLite implements
 * REPLACE as DELETE + INSERT, and `chapter.manga_id ... ON DELETE CASCADE` would
 * delete the manga's whole chapter list on every re-save).
 */
export async function safeRdbUpdate(store: relationalStore.RdbStore, table: string, values: relationalStore.ValuesBucket, key: string, keyValue: relationalStore.ValueType): Promise<number> {
  try {
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(table);
    predicates.equalTo(key, keyValue);
    return await store.update(values, predicates);
  } catch (error) {
    throw new Error(`RDB update failed: ${error instanceof Error ? error.message : String(error)}`);
  }
}

/**
 * Opens an explicit IMMEDIATE transaction. `createTransaction` is declared
 * `@throws BusinessError` in the SDK; without this wrapper its call sites are
 * flagged "Function may throw exceptions. Special handling is required." by
 * ArkTS, exactly like every other SDK call in this layer. The transaction
 * object still needs commit()/rollback() handling by the caller.
 */
export async function safeRdbCreateTransaction(store: relationalStore.RdbStore): Promise<relationalStore.Transaction> {
  try {
    return await store.createTransaction({ transactionType: relationalStore.TransactionType.IMMEDIATE });
  } catch (error) {
    throw new Error(`RDB create transaction failed: ${error instanceof Error ? error.message : String(error)}`);
  }
}

export async function safeRdbQuery(store: relationalStore.RdbStore, sql: string, args?: Array<relationalStore.ValueType>): Promise<relationalStore.ResultSet> {
  try { return await store.querySql(sql, args); }
  catch (error) { throw new Error(`RDB query failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export function safeRdbBegin(store: relationalStore.RdbStore): void {
  try { store.beginTransaction(); }
  catch (error) { throw new Error(`RDB begin transaction failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export function safeRdbCommit(store: relationalStore.RdbStore): void {
  try { store.commit(); }
  catch (error) { throw new Error(`RDB commit failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export function safeRdbRollback(store: relationalStore.RdbStore): void {
  try { store.rollBack(); }
  catch (error) { throw new Error(`RDB rollback failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export async function safeHttpRequest(request: http.HttpRequest, url: string, options: http.HttpRequestOptions): Promise<http.HttpResponse> {
  try { return await request.request(url, options); }
  catch (error) { throw new Error(`HTTP request failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export async function safeFileReadText(path: string): Promise<string> {
  try { return await fs.readText(path); }
  catch (error) { throw new Error(`File read failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export async function safeFileAccess(path: string): Promise<boolean> {
  try { return await fs.access(path); } catch (_) { return false; }
}

export async function safeFileList(path: string): Promise<string[]> {
  try { return await fs.listFile(path); } catch (_) { return []; }
}

export async function safeFileStat(path: string): Promise<fs.Stat | undefined> {
  try { return await fs.stat(path); } catch (_) { return undefined; }
}

export async function safeFileMkdir(path: string): Promise<void> {
  try { await fs.mkdir(path, true); } catch (_) { /* directory may already exist */ }
}

export async function safeFileUnlink(path: string): Promise<void> {
  try { await fs.unlink(path); } catch (_) { /* best-effort cleanup */ }
}

export async function safeFileRename(oldPath: string, newPath: string): Promise<void> {
  try { await fs.rename(oldPath, newPath); }
  catch (error) { throw new Error(`File rename failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export async function safeFileWrite(path: string, data: ArrayBuffer): Promise<void> {
  let file: fs.File | undefined;
  try {
    file = await fs.open(path, fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
    let remaining: ArrayBuffer = data;
    while (remaining.byteLength > 0) {
      const written: number = await fs.write(file.fd, remaining);
      if (written <= 0 || written > remaining.byteLength) throw new Error('Incomplete file write');
      if (written === remaining.byteLength) break;
      remaining = remaining.slice(written);
    }
    const fd: number = file.fd;
    file = undefined;
    await fs.close(fd);
  } catch (error) {
    throw new Error(`File write failed: ${error instanceof Error ? error.message : String(error)}`);
  } finally {
    if (file) {
      try { await fs.close(file.fd); } catch (_) { /* close best effort */ }
    }
  }
}

export async function safeFileWriteText(path: string, text: string): Promise<void> {
  let file: fs.File | undefined;
  try {
    file = await fs.open(path, fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
    await fs.write(file.fd, text);
  } catch (error) {
    throw new Error(`File text write failed: ${error instanceof Error ? error.message : String(error)}`);
  } finally {
    if (file) {
      try { await fs.close(file.fd); } catch (_) { /* close best effort */ }
    }
  }
}


export function safeResultFirstRow(result: relationalStore.ResultSet): boolean {
  try { return result.goToFirstRow(); }
  catch (error) { throw new Error(`RDB result first row failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export function safeResultNextRow(result: relationalStore.ResultSet): boolean {
  try { return result.goToNextRow(); }
  catch (error) { throw new Error(`RDB result next row failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export function safeResultClose(result: relationalStore.ResultSet): void {
  try { result.close(); }
  catch (error) { throw new Error(`RDB result close failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export function safeResultColumnIndex(result: relationalStore.ResultSet, column: string): number {
  try { return result.getColumnIndex(column); }
  catch (error) { throw new Error(`RDB column lookup failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export function safeResultString(result: relationalStore.ResultSet, index: number): string {
  try { return result.getString(index); }
  catch (error) { throw new Error(`RDB string read failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export function safeResultLong(result: relationalStore.ResultSet, index: number): number {
  try { return result.getLong(index); }
  catch (error) { throw new Error(`RDB long read failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export function safeResultDouble(result: relationalStore.ResultSet, index: number): number {
  try { return result.getDouble(index); }
  catch (error) { throw new Error(`RDB double read failed: ${error instanceof Error ? error.message : String(error)}`); }
}

export function safeResultIsNull(result: relationalStore.ResultSet, index: number): boolean {
  try { return result.isColumnNull(index); }
  catch (error) { throw new Error(`RDB null check failed: ${error instanceof Error ? error.message : String(error)}`); }
}



export async function safeFileCopy(source: string, destination: string): Promise<void> {
  try { await fs.copyFile(source, destination); }
  catch (error) { throw new Error(`File copy failed: ${error instanceof Error ? error.message : String(error)}`); }
}

/** Free bytes on the volume holding `path`; undefined when the API is unavailable. */
export async function safeFreeSpace(path: string): Promise<number | undefined> {
  try { return await statvfs.getFreeSize(path); }
  catch (error) { return undefined; }
}
