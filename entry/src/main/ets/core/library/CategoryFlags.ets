/**
 * Pure, SDK-free helpers for reading and editing a category's `flags` value.
 *
 * `LibraryCategory.flags` is a DECIMAL STRING because the upstream Kotlin field
 * is a 64-bit Long that can exceed Number.MAX_SAFE_INTEGER. ArkTS does not
 * reliably expose `bigint`, so every operation below works on decimal digit
 * strings instead of JS numbers or BigInt — no precision is ever lost and no
 * `@ohos` import is needed, which keeps this module runnable in the Node
 * harness (tools/category-flags.test.mjs).
 *
 * The SEMANTIC meaning of the bits lives in CategorySortMode.ets, which was
 * cross-checked against upstream LibrarySortMode.kt / Flag.kt. This module only
 * provides exact bit-level primitives; it deliberately exposes no "toggle bit
 * N" UI definitions, because bits 2..5 are a sort-type field and bit 6 is a
 * direction bit — toggling them individually would corrupt the sort mode.
 */

/**
 * Normalise arbitrary input into a canonical non-negative decimal string.
 * Any blank, signed, or non-digit input is treated as '0' rather than throwing.
 */
export function normalizeFlags(input: string): string {
  const trimmed: string = input.trim();
  if (trimmed.length === 0) return '0';
  let digits: string = '';
  for (let i: number = 0; i < trimmed.length; i++) {
    const code: number = trimmed.charCodeAt(i);
    if (code < 48 || code > 57) return '0';
    digits += trimmed.charAt(i);
  }
  let start: number = 0;
  while (start < digits.length - 1 && digits.charAt(start) === '0') start++;
  return digits.substring(start);
}

/**
 * True only for a clean non-negative decimal string (whitespace and leading
 * zeros allowed). Unlike normalizeFlags this REJECTS junk instead of silently
 * turning it into '0', so an editor can refuse to write a mistyped value.
 */
export function isValidFlags(input: string): boolean {
  const trimmed: string = input.trim();
  if (trimmed.length === 0) return false;
  for (let i: number = 0; i < trimmed.length; i++) {
    const code: number = trimmed.charCodeAt(i);
    if (code < 48 || code > 57) return false;
  }
  return true;
}

/** Parse a flags string into its canonical decimal form (string, not bigint). */
export function parseFlags(flags: string): string {
  return normalizeFlags(flags);
}

/** Format a decimal-string value back into canonical form. */
export function formatFlags(value: string): string {
  return normalizeFlags(value);
}

function div2(value: string): string {
  let out: string = '';
  let carry: number = 0;
  for (let i: number = 0; i < value.length; i++) {
    const digit: number = value.charCodeAt(i) - 48;
    const current: number = carry * 10 + digit;
    const quotient: number = Math.floor(current / 2);
    carry = current % 2;
    if (out.length > 0 || quotient > 0) out += String.fromCharCode(48 + quotient);
  }
  return out.length > 0 ? out : '0';
}

function isOdd(value: string): boolean {
  if (value.length === 0) return false;
  return (value.charCodeAt(value.length - 1) - 48) % 2 === 1;
}

function times2(value: string): string {
  let out: string = '';
  let carry: number = 0;
  for (let i: number = value.length - 1; i >= 0; i--) {
    const digit: number = value.charCodeAt(i) - 48;
    const current: number = digit * 2 + carry;
    out = String.fromCharCode(48 + (current % 10)) + out;
    carry = Math.floor(current / 10);
  }
  if (carry > 0) out = String.fromCharCode(48 + carry) + out;
  return out.length > 0 ? out : '0';
}

function pow2(bit: number): string {
  let value: string = '1';
  for (let k: number = 0; k < bit; k++) value = times2(value);
  return value;
}

function addDecimal(a: string, b: string): string {
  let i: number = a.length - 1;
  let j: number = b.length - 1;
  let carry: number = 0;
  let out: string = '';
  while (i >= 0 || j >= 0 || carry > 0) {
    const da: number = i >= 0 ? a.charCodeAt(i) - 48 : 0;
    const db: number = j >= 0 ? b.charCodeAt(j) - 48 : 0;
    const sum: number = da + db + carry;
    out = String.fromCharCode(48 + (sum % 10)) + out;
    carry = Math.floor(sum / 10);
    i--;
    j--;
  }
  return out.length > 0 ? out : '0';
}

/** Subtract b from a, assuming a >= b numerically (guarded by hasFlag). */
function subDecimal(a: string, b: string): string {
  let i: number = a.length - 1;
  let j: number = b.length - 1;
  let borrow: number = 0;
  let out: string = '';
  while (i >= 0) {
    let da: number = a.charCodeAt(i) - 48 - borrow;
    const db: number = j >= 0 ? b.charCodeAt(j) - 48 : 0;
    if (da < db) {
      da += 10;
      borrow = 1;
    } else {
      borrow = 0;
    }
    out = String.fromCharCode(48 + (da - db)) + out;
    i--;
    j--;
  }
  let start: number = 0;
  while (start < out.length - 1 && out.charAt(start) === '0') start++;
  return out.substring(start);
}

/** True when bit `bit` is set. Negative/invalid bits are simply false. */
export function hasFlag(flags: string, bit: number): boolean {
  if (bit < 0) return false;
  let value: string = normalizeFlags(flags);
  for (let k: number = 0; k < bit; k++) value = div2(value);
  return isOdd(value);
}

/** Return a NEW decimal string with one bit set or cleared; never mutates input. */
export function withFlag(flags: string, bit: number, enabled: boolean): string {
  const value: string = normalizeFlags(flags);
  if (bit < 0) return value;
  const mask: string = pow2(bit);
  const present: boolean = hasFlag(value, bit);
  if (enabled && !present) return addDecimal(value, mask);
  if (!enabled && present) return subDecimal(value, mask);
  return value;
}
