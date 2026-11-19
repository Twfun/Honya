/**
 * Minimal HTML tokenizer, element tree and CSS-subset matcher.
 * The ArkTS runtime has no DOM, so Legado rule evaluation needs its own document model.
 * Supported selectors: tag, #id, .class, [attr], [attr=value], [attr~=value], [attr^=value],
 * [attr$=value], [attr*=value], :first-child, :last-child, :nth-child(n), descendant, child and adjacent sibling combinators.
 */

const VOID_TAGS: string[] = ['area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', 'wbr'];
const RAW_TEXT_TAGS: string[] = ['script', 'style'];

export class HtmlNode {
  readonly tag: string;
  readonly attributes: Map<string, string>;
  readonly children: HtmlNode[];
  readonly text: string;
  parent: HtmlNode | undefined;

  constructor(tag: string, attributes: Map<string, string>, children: HtmlNode[], text: string) {
    this.tag = tag;
    this.attributes = attributes;
    this.children = children;
    this.text = text;
    this.parent = undefined;
  }

  static element(tag: string, attributes: Map<string, string>): HtmlNode {
    return new HtmlNode(tag, attributes, [], '');
  }

  static textNode(text: string): HtmlNode {
    return new HtmlNode('', new Map<string, string>(), [], text);
  }

  isElement(): boolean { return this.tag.length > 0; }

  attr(name: string): string | undefined {
    return this.attributes.get(name.toLowerCase());
  }

  id(): string { return this.attr('id') ?? ''; }

  classes(): string[] {
    const raw: string = this.attr('class') ?? '';
    return raw.split(/\s+/).filter((item: string): boolean => item.length > 0);
  }

  textContent(): string {
    if (!this.isElement()) return this.text;
    let value: string = '';
    for (const child of this.children) value += child.textContent();
    return value;
  }

  innerHtml(): string {
    let value: string = '';
    for (const child of this.children) value += child.outerHtml();
    return value;
  }

  outerHtml(): string {
    if (!this.isElement()) return escapeText(this.text);
    let attrs: string = '';
    this.attributes.forEach((value: string, key: string) => { attrs += ` ${key}="${escapeAttribute(value)}"`; });
    if (VOID_TAGS.includes(this.tag)) return `<${this.tag}${attrs}/>`;
    return `<${this.tag}${attrs}>${this.innerHtml()}</${this.tag}>`;
  }
}

export class HtmlDocument {
  readonly root: HtmlNode;

  constructor(root: HtmlNode) { this.root = root; }

  selectAll(selector: string): HtmlNode[] {
    return querySelectorAll(this.root, selector);
  }
}

/** Descendant match of a CSS-subset selector inside an arbitrary subtree. */
export function querySelectorAll(scope: HtmlNode, selector: string): HtmlNode[] {
  const groups: SelectorGroup[] = parseSelector(selector);
  if (groups.length === 0) return [];
  const matched: HtmlNode[] = [];
  const walk = (node: HtmlNode): void => {
    for (const child of node.children) {
      if (child.isElement()) {
        for (const group of groups) {
          if (matchesGroup(child, group)) { matched.push(child); break; }
        }
      }
      walk(child);
    }
  };
  walk(scope);
  return matched;
}

class AttributeSelector {
  readonly name: string;
  readonly op: string;
  readonly value: string;

  constructor(name: string, op: string, value: string) {
    this.name = name;
    this.op = op;
    this.value = value;
  }
}

class PseudoSelector {
  readonly name: string;
  readonly arg: string;

  constructor(name: string, arg: string) {
    this.name = name;
    this.arg = arg;
  }
}

class CompoundSelector {
  tag: string = '';
  id: string = '';
  classes: string[] = [];
  attrs: AttributeSelector[] = [];
  pseudo: PseudoSelector | undefined = undefined;
}

class SelectorStep {
  readonly combinator: string;
  readonly compound: CompoundSelector;

  constructor(combinator: string, compound: CompoundSelector) {
    this.combinator = combinator;
    this.compound = compound;
  }
}

class SelectorGroup {
  readonly steps: SelectorStep[];

  constructor(steps: SelectorStep[]) { this.steps = steps; }
}

export function parseHtml(html: string): HtmlDocument {
  const root: HtmlNode = HtmlNode.element('#document', new Map<string, string>());
  const stack: HtmlNode[] = [root];
  let cursor: number = 0;
  while (cursor < html.length) {
    const open: number = html.indexOf('<', cursor);
    if (open < 0) {
      appendText(stack[stack.length - 1], html.substring(cursor));
      break;
    }
    if (open > cursor) appendText(stack[stack.length - 1], html.substring(cursor, open));
    if (html.startsWith('<!--', open)) {
      const end: number = html.indexOf('-->', open + 4);
      cursor = end < 0 ? html.length : end + 3;
      continue;
    }
    if (html.startsWith('<!', open) || html.startsWith('<?', open)) {
      const end: number = html.indexOf('>', open);
      cursor = end < 0 ? html.length : end + 1;
      continue;
    }
    if (html.startsWith('</', open)) {
      const end: number = html.indexOf('>', open);
      if (end < 0) { cursor = html.length; continue; }
      closeTag(stack, html.substring(open + 2, end).trim().toLowerCase());
      cursor = end + 1;
      continue;
    }
    const parsed: ParsedTag = parseTag(html, open);
    if (parsed.consumed <= 0) {
      appendText(stack[stack.length - 1], '<');
      cursor = open + 1;
      continue;
    }
    const element: HtmlNode = HtmlNode.element(parsed.tag, parsed.attributes);
    element.parent = stack[stack.length - 1];
    stack[stack.length - 1].children.push(element);
    cursor = open + parsed.consumed;
    if (RAW_TEXT_TAGS.includes(parsed.tag)) {
      const closeMarker: string = `</${parsed.tag}`;
      const closeAt: number = html.toLowerCase().indexOf(closeMarker, cursor);
      const rawEnd: number = closeAt < 0 ? html.length : closeAt;
      if (rawEnd > cursor) appendText(element, html.substring(cursor, rawEnd));
      if (closeAt < 0) { cursor = html.length; continue; }
      const closeEnd: number = html.indexOf('>', closeAt);
      cursor = closeEnd < 0 ? html.length : closeEnd + 1;
      continue;
    }
    if (!parsed.selfClosing && !VOID_TAGS.includes(parsed.tag)) stack.push(element);
  }
  return new HtmlDocument(root);
}

class ParsedTag {
  readonly tag: string;
  readonly attributes: Map<string, string>;
  readonly selfClosing: boolean;
  readonly consumed: number;

  constructor(tag: string, attributes: Map<string, string>, selfClosing: boolean, consumed: number) {
    this.tag = tag;
    this.attributes = attributes;
    this.selfClosing = selfClosing;
    this.consumed = consumed;
  }
}

function parseTag(html: string, start: number): ParsedTag {
  const attributes: Map<string, string> = new Map<string, string>();
  let cursor: number = start + 1;
  let name: string = '';
  while (cursor < html.length) {
    const char: string = html[cursor];
    if (char === ' ' || char === '\t' || char === '\n' || char === '\r' || char === '\f' || char === '/' || char === '>') break;
    name += char;
    cursor++;
  }
  if (name.length === 0) return new ParsedTag('', attributes, false, 0);
  let selfClosing: boolean = false;
  while (cursor < html.length) {
    const char: string = html[cursor];
    if (char === '>') { cursor++; break; }
    if (char === '/' && html[cursor + 1] === '>') { selfClosing = true; cursor += 2; break; }
    if (isSpace(char)) { cursor++; continue; }
    let attrName: string = '';
    while (cursor < html.length && !isSpace(html[cursor]) && html[cursor] !== '=' && html[cursor] !== '/' && html[cursor] !== '>') {
      attrName += html[cursor];
      cursor++;
    }
    if (attrName.length === 0) { cursor++; continue; }
    while (cursor < html.length && isSpace(html[cursor])) cursor++;
    let value: string = '';
    if (html[cursor] === '=') {
      cursor++;
      while (cursor < html.length && isSpace(html[cursor])) cursor++;
      const quote: string = html[cursor];
      if (quote === '"' || quote === "'") {
        const end: number = html.indexOf(quote, cursor + 1);
        if (end < 0) { value = html.substring(cursor + 1); cursor = html.length; }
        else { value = html.substring(cursor + 1, end); cursor = end + 1; }
      } else {
        while (cursor < html.length && !isSpace(html[cursor]) && html[cursor] !== '>') { value += html[cursor]; cursor++; }
      }
    }
    attributes.set(attrName.toLowerCase(), decodeEntities(value));
  }
  return new ParsedTag(name.toLowerCase(), attributes, selfClosing, cursor - start);
}

function isSpace(char: string): boolean {
  return char === ' ' || char === '\t' || char === '\n' || char === '\r' || char === '\f';
}

function appendText(parent: HtmlNode, raw: string): void {
  if (raw.length === 0) return;
  const node: HtmlNode = HtmlNode.textNode(decodeEntities(raw));
  node.parent = parent;
  parent.children.push(node);
}

function closeTag(stack: HtmlNode[], name: string): void {
  for (let depth: number = stack.length - 1; depth >= 1; depth--) {
    if (stack[depth].tag !== name) continue;
    stack.splice(depth, stack.length - depth);
    return;
  }
}

function parseSelector(selector: string): SelectorGroup[] {
  const groups: SelectorGroup[] = [];
  for (const raw of selector.split(',')) {
    const trimmed: string = raw.trim();
    if (trimmed.length === 0) continue;
    const steps: SelectorStep[] = [];
    let combinator: string = '';
    let index: number = 0;
    while (index < trimmed.length) {
      const char: string = trimmed[index];
      if (isSpace(char)) { index++; if (steps.length > 0 && combinator.length === 0) combinator = ' '; continue; }
      if (char === '>' || char === '+') { index++; combinator = char; continue; }
      const read: CompoundRead = readCompound(trimmed, index);
      if (read.next === index) break;
      steps.push(new SelectorStep(steps.length === 0 ? '' : combinator, read.compound));
      combinator = '';
      index = read.next;
    }
    if (steps.length > 0) groups.push(new SelectorGroup(steps));
  }
  return groups;
}

class CompoundRead {
  readonly compound: CompoundSelector;
  readonly next: number;

  constructor(compound: CompoundSelector, next: number) {
    this.compound = compound;
    this.next = next;
  }
}

function readCompound(selector: string, start: number): CompoundRead {
  const compound: CompoundSelector = new CompoundSelector();
  let cursor: number = start;
  while (cursor < selector.length) {
    const char: string = selector[cursor];
    if (isSpace(char) || char === '>' || char === ',') break;
    if (char === '#') {
      const read: TokenRead = readToken(selector, cursor + 1);
      compound.id = read.value;
      cursor = read.next;
    } else if (char === '.') {
      const read: TokenRead = readToken(selector, cursor + 1);
      compound.classes.push(read.value);
      cursor = read.next;
    } else if (char === '[') {
      const end: number = selector.indexOf(']', cursor);
      if (end < 0) break;
      compound.attrs.push(parseAttributeSelector(selector.substring(cursor + 1, end)));
      cursor = end + 1;
    } else if (char === ':') {
      const read: TokenRead = readToken(selector, cursor + 1);
      let arg: string = '';
      let next: number = read.next;
      if (selector[next] === '(') {
        const close: number = selector.indexOf(')', next);
        if (close < 0) break;
        arg = selector.substring(next + 1, close).trim();
        next = close + 1;
      }
      compound.pseudo = new PseudoSelector(read.value, arg);
      cursor = next;
    } else {
      const read: TokenRead = readToken(selector, cursor);
      if (read.value.length === 0) break;
      if (compound.tag.length === 0) compound.tag = read.value.toLowerCase();
      cursor = read.next;
    }
  }
  return new CompoundRead(compound, cursor);
}

class TokenRead {
  readonly value: string;
  readonly next: number;

  constructor(value: string, next: number) {
    this.value = value;
    this.next = next;
  }
}

function readToken(selector: string, start: number): TokenRead {
  let value: string = '';
  let cursor: number = start;
  while (cursor < selector.length) {
    const char: string = selector[cursor];
    const plain: boolean = (char >= 'a' && char <= 'z') || (char >= 'A' && char <= 'Z') || (char >= '0' && char <= '9');
    if (!plain && char !== '_' && char !== '-' && char.charCodeAt(0) < 0xa0) break;
    value += char;
    cursor++;
  }
  return new TokenRead(value, cursor);
}

function parseAttributeSelector(raw: string): AttributeSelector {
  const operators: string[] = ['~=', '^=', '$=', '*=', '='];
  for (const op of operators) {
    const at: number = raw.indexOf(op);
    if (at < 0) continue;
    const name: string = raw.substring(0, at).trim();
    let value: string = raw.substring(at + op.length).trim();
    if ((value.startsWith('"') && value.endsWith('"')) || (value.startsWith("'") && value.endsWith("'"))) {
      value = value.substring(1, value.length - 1);
    }
    return new AttributeSelector(name.toLowerCase(), op, value);
  }
  return new AttributeSelector(raw.trim().toLowerCase(), '', '');
}

function matchesGroup(node: HtmlNode, group: SelectorGroup): boolean {
  const steps: SelectorStep[] = group.steps;
  const last: SelectorStep = steps[steps.length - 1];
  if (!matchesCompound(node, last.compound)) return false;
  let current: HtmlNode = node;
  for (let index: number = steps.length - 2; index >= 0; index--) {
    const relation: SelectorStep = steps[index + 1];
    const target: SelectorStep = steps[index];
    const parent: HtmlNode | undefined = current.parent;
    if (!parent) return false;
    if (relation.combinator === '>') {
      if (!matchesCompound(parent, target.compound)) return false;
      current = parent;
      continue;
    }
    if (relation.combinator === '+') {
      const siblings: HtmlNode[] = parent.children;
      let previous: number = siblings.indexOf(current) - 1;
      while (previous >= 0 && !siblings[previous].isElement()) previous--;
      if (previous < 0 || !matchesCompound(siblings[previous], target.compound)) return false;
      current = siblings[previous];
      continue;
    }
    let walker: HtmlNode | undefined = parent;
    let found: HtmlNode | undefined;
    while (walker) {
      if (matchesCompound(walker, target.compound)) { found = walker; break; }
      walker = walker.parent;
    }
    if (!found) return false;
    current = found;
  }
  return true;
}

function matchesCompound(node: HtmlNode, compound: CompoundSelector): boolean {
  if (compound.tag.length > 0 && compound.tag !== '*' && node.tag !== compound.tag) return false;
  if (compound.id.length > 0 && node.id() !== compound.id) return false;
  const classes: string[] = node.classes();
  for (const required of compound.classes) {
    if (!classes.includes(required)) return false;
  }
  for (const attr of compound.attrs) {
    if (!matchesAttribute(node, attr)) return false;
  }
  if (compound.pseudo && !matchesPseudo(node, compound.pseudo)) return false;
  return true;
}

function matchesAttribute(node: HtmlNode, selector: AttributeSelector): boolean {
  const value: string | undefined = node.attr(selector.name);
  if (value === undefined) return false;
  if (selector.op.length === 0) return true;
  if (selector.op === '=') return value === selector.value;
  if (selector.op === '~=') return value.split(/\s+/).includes(selector.value);
  if (selector.op === '^=') return value.startsWith(selector.value);
  if (selector.op === '$=') return value.endsWith(selector.value);
  if (selector.op === '*=') return value.includes(selector.value);
  return false;
}

function matchesPseudo(node: HtmlNode, pseudo: PseudoSelector): boolean {
  const parent: HtmlNode | undefined = node.parent;
  if (!parent) return false;
  const elements: HtmlNode[] = parent.children.filter((item: HtmlNode): boolean => item.isElement());
  if (pseudo.name === 'first-child') return elements.length > 0 && elements[0] === node;
  if (pseudo.name === 'last-child') return elements.length > 0 && elements[elements.length - 1] === node;
  if (pseudo.name === 'nth-child') {
    const position: number = elements.indexOf(node) + 1;
    const expected: number = Number.parseInt(pseudo.arg, 10);
    return Number.isFinite(expected) && position === expected;
  }
  return false;
}

function escapeText(value: string): string {
  return value.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
}

function escapeAttribute(value: string): string {
  return escapeText(value).replace(/"/g, '&quot;');
}

export function decodeEntities(value: string): string {
  if (!value.includes('&')) return value;
  return value.replace(/&(#x?[0-9a-fA-F]+|[a-zA-Z]+);/g, (match: string, entity: string): string => {
    if (entity.startsWith('#x') || entity.startsWith('#X')) {
      const code: number = Number.parseInt(entity.substring(2), 16);
      return Number.isFinite(code) ? String.fromCharCode(code) : match;
    }
    if (entity.startsWith('#')) {
      const code: number = Number.parseInt(entity.substring(1), 10);
      return Number.isFinite(code) ? String.fromCharCode(code) : match;
    }
    const named: string = namedEntity(entity);
    return named.length > 0 ? named : match;
  });
}

function namedEntity(name: string): string {
  if (name === 'amp') return '&';
  if (name === 'lt') return '<';
  if (name === 'gt') return '>';
  if (name === 'quot') return '"';
  if (name === 'apos') return "'";
  if (name === 'nbsp') return ' ';
  if (name === 'hellip') return '…';
  if (name === 'mdash') return '—';
  if (name === 'ndash') return '–';
  if (name === 'copy') return '©';
  return '';
}
