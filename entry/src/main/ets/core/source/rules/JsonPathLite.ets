/**
 * JSONPath subset for `@json:` Legado rules.
 * Supports `$`, `.name`, `['name']`, `[index]`, `[*]` and `..name` descendant search.
 * Array filters support only own-field equality and inequality against scalar literals.
 */

/** Evaluates a path against an already parsed JSON value and returns raw matches. */
export function selectJsonValues(root: Object, path: string, skipEmpty: boolean = false): Object[] {
  const trimmed: string = path.trim();
  if (trimmed.length === 0) return [];
  let current: Object[] = [root];
  const tokens: (string | JsonFilter)[] = tokenize(trimmed.startsWith('$') ? trimmed.substring(1) : trimmed);
  for (const token of tokens) {
    const next: Object[] = [];
    if (token instanceof JsonFilter) {
      for (const item of current) {
        const rows: Object[] | undefined = asArray(item);
        if (!rows) continue;
        for (const row of rows) {
          if (token.matches(row)) next.push(row);
        }
      }
    } else if (token === '..*') {
      for (const item of current) collectDescendants(item, next);
    } else if (token.startsWith('..')) {
      const key: string = token.substring(2);
      for (const item of current) collectDescendantsByKey(item, key, next);
    } else if (token === '*') {
      for (const item of current) collectMembers(item, undefined, next);
    } else {
      for (const item of current) collectMembers(item, token, next);
    }
    current = next;
    if (current.length === 0) break;
  }
  if (!skipEmpty) return current;
  return current.filter((value: Object): boolean => {
    if (value === null || value === undefined) return false;
    if (typeof value === 'string') return (value as string).trim().length > 0;
    const array: Object[] | undefined = asArray(value);
    return array === undefined || array.length > 0;
  });
}

/** Evaluates a path against an already parsed JSON value and returns string matches. */
export function evaluateJsonValue(root: Object, path: string, skipEmpty: boolean = false): string[] {
  return selectJsonValues(root, path, skipEmpty).map((item: Object): string => stringifyValue(item));
}

export function evaluateJsonPath(body: string, path: string): string[] {
  return evaluateJsonValue(requireJsonBody(body), path);
}

export function parseJsonBody(body: string): Object | undefined {
  const trimmed: string = body.trim();
  if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) return undefined;
  try {
    return JSON.parse(trimmed) as Object;
  } catch (_) {
    return undefined;
  }
}

export function requireJsonBody(body: string): Object {
  try {
    const parsed: Object | null = JSON.parse(body) as Object | null;
    if (parsed === null) throw new Error('内容为 null');
    return parsed;
  } catch (error) {
    throw new Error(`规则源返回内容不是合法 JSON：${error instanceof Error ? error.message : String(error)}`);
  }
}

function tokenize(path: string): (string | JsonFilter)[] {
  const tokens: (string | JsonFilter)[] = [];
  let cursor: number = 0;
  while (cursor < path.length) {
    if (path.startsWith('..', cursor)) {
      cursor += 2;
      const read: TokenRead = readKey(path, cursor);
      tokens.push(read.value.length > 0 ? `..${read.value}` : '..*');
      cursor = read.next;
      continue;
    }
    const char: string = path[cursor];
    if (char === '.' || char === ' ') { cursor++; continue; }
    if (char === '[') {
      const end: number = closingBracket(path, cursor);
      if (end < 0) {
        if (path.substring(cursor + 1).trim().startsWith('?')) throw new Error('JSONPath 过滤器缺少结束括号');
        break;
      }
      let inner: string = path.substring(cursor + 1, end).trim();
      if (inner.startsWith('?')) {
        tokens.push(parseFilter(inner));
      } else {
        if ((inner.startsWith("'") && inner.endsWith("'")) || (inner.startsWith('"') && inner.endsWith('"'))) {
          inner = inner.substring(1, inner.length - 1);
        }
        tokens.push(inner);
      }
      cursor = end + 1;
      continue;
    }
    const read: TokenRead = readKey(path, cursor);
    if (read.value.length === 0) { cursor++; continue; }
    tokens.push(read.value);
    cursor = read.next;
  }
  return tokens;
}

function closingBracket(path: string, start: number): number {
  let content: number = start + 1;
  while (content < path.length && path[content].trim().length === 0) content++;
  const filter: boolean = path[content] === '?';
  let depth: number = 1;
  let quote: string = '';
  for (let cursor: number = start + 1; cursor < path.length; cursor++) {
    const char: string = path[cursor];
    if (quote.length > 0) {
      if (char === '\\') cursor++;
      else if (char === quote) quote = '';
    } else if ((filter || cursor === content) && (char === '"' || char === "'")) {
      quote = char;
    } else if (filter && char === '[') {
      depth++;
    } else if (char === ']') {
      depth--;
      if (depth === 0) return cursor;
    }
  }
  return -1;
}

function parseFilter(text: string): JsonFilter {
  const pattern: RegExp = /^\?\(\s*@\.([A-Za-z_$][\w$-]*(?:\.[A-Za-z_$][\w$-]*)*)\s*(==|!=)\s*([\s\S]+?)\s*\)$/;
  const match: RegExpExecArray | null = pattern.exec(text);
  if (!match) throw new Error('JSONPath 不支持此过滤器，仅支持字段与字面量的 == 或 != 比较');
  const keys: string[] = match[1].split('.');
  if (keys.length > 16) throw new Error('JSONPath 过滤器字段最多支持 16 层');
  const raw: string = match[3];
  let value: Object | null;
  if (raw.startsWith("'")) {
    if (!/^'(?:[^'\\\x00-\x1f]|\\['\\])*'$/.test(raw)) {
      throw new Error('JSONPath 过滤器包含不支持的单引号字符串');
    }
    value = raw.substring(1, raw.length - 1).replace(/\\(['\\])/g, '$1');
  } else {
    try {
      value = JSON.parse(raw) as Object | null;
    } catch (_) {
      throw new Error('JSONPath 过滤器包含无效的字面量');
    }
    if (value !== null && typeof value !== 'string' && typeof value !== 'number' && typeof value !== 'boolean') {
      throw new Error('JSONPath 过滤器只支持字符串、数字、布尔值和 null');
    }
  }
  return new JsonFilter(keys, match[2] === '==', value);
}

class JsonFilter {
  private readonly keys: string[];
  private readonly equal: boolean;
  private readonly literal: Object | null;

  constructor(keys: string[], equal: boolean, literal: Object | null) {
    this.keys = keys;
    this.equal = equal;
    this.literal = literal;
  }

  matches(row: Object): boolean {
    let value: Object = row;
    for (const key of this.keys) {
      const record: Record<string, Object> | undefined = asRecord(value);
      if (!record || !Object.keys(record).includes(key)) return false;
      value = record[key];
    }
    return (value === this.literal) === this.equal;
  }
}

class TokenRead {
  readonly value: string;
  readonly next: number;

  constructor(value: string, next: number) {
    this.value = value;
    this.next = next;
  }
}

function readKey(path: string, start: number): TokenRead {
  let value: string = '';
  let cursor: number = start;
  while (cursor < path.length) {
    const char: string = path[cursor];
    if (char === '.' || char === '[' || char === ']' || char === ' ') break;
    value += char;
    cursor++;
  }
  return new TokenRead(value, cursor);
}

function collectMembers(item: Object, token: string | undefined, out: Object[]): void {
  const array: Object[] | undefined = asArray(item);
  if (array) {
    if (token === undefined || token === '*') {
      for (const element of array) out.push(element);
      return;
    }
    const index: number = Number.parseInt(token, 10);
    if (Number.isFinite(index)) {
      const resolved: number = index < 0 ? array.length + index : index;
      if (resolved >= 0 && resolved < array.length) out.push(array[resolved]);
    }
    return;
  }
  const record: Record<string, Object> | undefined = asRecord(item);
  if (!record) return;
  if (token === undefined) {
    for (const key of Object.keys(record)) {
      const member: Object | undefined = record[key];
      if (member !== undefined && member !== null) out.push(member);
    }
    return;
  }
  const value: Object | undefined = record[token];
  if (value !== undefined && value !== null) out.push(value);
}

function collectDescendants(item: Object, out: Object[]): void {
  const array: Object[] | undefined = asArray(item);
  if (array) {
    for (const element of array) { out.push(element); collectDescendants(element, out); }
    return;
  }
  const record: Record<string, Object> | undefined = asRecord(item);
  if (!record) return;
  const keys: string[] = Object.keys(record);
  for (const key of keys) {
    const value: Object | undefined = record[key];
    if (value === undefined || value === null) continue;
    out.push(value);
    collectDescendants(value, out);
  }
}

function collectDescendantsByKey(item: Object, key: string, out: Object[]): void {
  const array: Object[] | undefined = asArray(item);
  if (array) {
    for (const element of array) collectDescendantsByKey(element, key, out);
    return;
  }
  const record: Record<string, Object> | undefined = asRecord(item);
  if (!record) return;
  const direct: Object | undefined = record[key];
  if (direct !== undefined && direct !== null) out.push(direct);
  const keys: string[] = Object.keys(record);
  for (const child of keys) {
    const value: Object | undefined = record[child];
    if (value === undefined || value === null) continue;
    if (asArray(value) || asRecord(value)) collectDescendantsByKey(value, key, out);
  }
}

function asArray(value: Object): Object[] | undefined {
  return Array.isArray(value) ? value as Object[] : undefined;
}

function asRecord(value: Object): Record<string, Object> | undefined {
  if (Array.isArray(value)) return undefined;
  if (value === null || typeof value !== 'object') return undefined;
  return value as Record<string, Object>;
}

function stringifyValue(value: Object): string {
  if (typeof value === 'string') return value as string;
  if (typeof value === 'number' || typeof value === 'boolean') return String(value);
  return JSON.stringify(value);
}
