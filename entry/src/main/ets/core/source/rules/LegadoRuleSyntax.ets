import { HtmlNode, querySelectorAll } from './HtmlDocument';

/**
 * Legado rule string evaluation, restricted to a declarative subset.
 * Supported: `@css:` selectors, `@json:` paths (via JsonPathLite), legacy `class./id./tag./text./index.`
 * chains, `&&` joins and `||` fallbacks, and attribute/text/html accessors.
 * Deliberately unsupported: `@js:`, `<js>`, `@jsLib:` and any other script form. Imported sources that
 * rely on scripts are reported as unsupported instead of being executed.
 */

export type RuleStepKind = 'css' | 'class' | 'id' | 'tag' | 'text' | 'index';

export class RuleStep {
  readonly kind: RuleStepKind;
  readonly value: string;

  constructor(kind: RuleStepKind, value: string) {
    this.kind = kind;
    this.value = value;
  }
}

export class ParsedRule {
  readonly steps: RuleStep[];
  readonly accessor: string;
  readonly xpath?: XPathPath;

  constructor(steps: RuleStep[], accessor: string, xpath?: XPathPath) {
    this.steps = steps;
    this.accessor = accessor;
    this.xpath = xpath;
  }
}

const TEXT_ACCESSORS: string[] = ['text', 'content', 'textNodes'];
const HTML_ACCESSORS: string[] = ['html', 'innerHtml', 'innerHTML'];
const IMAGE_ATTRIBUTES: string[] = ['src', 'data-src', 'data-original', 'data-echo', 'data-url', 'data-cfg-src', 'href'];
const ACCESSOR_KEYWORDS: string[] = [
  'text', 'textNodes', 'html', 'innerHtml', 'innerHTML', 'outerHtml', 'content',
  'href', 'src', 'url', 'value', 'alt', 'title', 'data', 'id', 'class', 'style', 'srcset', 'poster'
];
const ATTRIBUTE_ACCESSOR: RegExp = /^[a-zA-Z][a-zA-Z0-9]*(-[a-zA-Z0-9]+)+$/;

/**
 * Distinguishes a trailing accessor (`@text`, `@data-original`) from a selector that merely ends a rule
 * (`#chapter-list`, `.listmain dd`). Misreading this silently returns the whole document.
 */
export function looksLikeAccessor(segment: string): boolean {
  const value: string = segment.trim();
  if (value.length === 0) return false;
  if (ACCESSOR_KEYWORDS.includes(value)) return true;
  return ATTRIBUTE_ACCESSOR.test(value);
}

export function assertNoScript(rule: string, where: string): void {
  if (rule.includes('@js:') || rule.includes('<js>') || rule.includes('@jsLib:')) {
    throw new Error(`${where} 使用了脚本规则，鸿蒙端不执行远端脚本`);
  }
}

export function interpolate(rule: string, variables: Map<string, string>): string {
  const pageText: string = variables.get('page') ?? '';
  const pageNum: number = Number(pageText);
  const withOffsets: string = Number.isSafeInteger(pageNum) && pageNum > 0
    ? rule.replace(/\{\{\s*offset:(\d+)\s*\}\}/g, (_match: string, stepText: string): string => {
      const step: number = Number(stepText);
      return Number.isSafeInteger(step) && step > 0 ? `${(pageNum - 1) * step}` : '0';
    })
    : rule;
  return withOffsets.replace(/\{\{\s*([A-Za-z0-9_.\-]+)\s*\}\}/g, (match: string, name: string): string => {
    const value: string | undefined = variables.get(name);
    return value === undefined ? match : value;
  });
}

export function parseRule(rule: string): ParsedRule {
  const trimmed: string = rule.trim();
  if (trimmed.length === 0) return new ParsedRule([], 'text');
  if (/^@xpath:/i.test(trimmed)) {
    const path: XPathPath = parseXPath(trimmed.substring(7).trim());
    return new ParsedRule([], path.attribute ?? 'text', path);
  }
  if (trimmed.startsWith('@css:')) {
    const body: string = trimmed.substring(5);
    const at: number = body.lastIndexOf('@');
    if (at > 0) {
      const tail: string = body.substring(at + 1).trim();
      if (looksLikeAccessor(tail)) return new ParsedRule([new RuleStep('css', body.substring(0, at).trim())], tail);
    }
    return new ParsedRule([new RuleStep('css', body.trim())], 'text');
  }
  const segments: string[] = trimmed.split('@').filter((item: string): boolean => item.trim().length > 0);
  const steps: RuleStep[] = [];
  let accessor: string = 'text';
  for (let index: number = 0; index < segments.length; index++) {
    const segment: string = segments[index].trim();
    const step: RuleStep | undefined = legacyStep(segment);
    if (step) { steps.push(step); continue; }
    const isLast: boolean = index === segments.length - 1;
    if (isLast && looksLikeAccessor(segment) && (steps.length > 0 || segments.length === 1)) {
      accessor = segment;
      continue;
    }
    steps.push(new RuleStep('css', segment));
  }
  return new ParsedRule(steps, accessor);
}

function legacyStep(segment: string): RuleStep | undefined {
  if (segment.startsWith('class.')) return new RuleStep('class', segment.substring(6));
  if (segment.startsWith('id.')) return new RuleStep('id', segment.substring(3));
  if (segment.startsWith('tag.')) return new RuleStep('tag', segment.substring(4));
  if (segment.startsWith('text.')) return new RuleStep('text', segment.substring(5));
  if (segment.startsWith('index.')) return new RuleStep('index', segment.substring(6));
  return undefined;
}

/** Evaluates `||` alternatives and `&&` joins, returning one string per matched node. */
export function evaluateTexts(scope: HtmlNode[], rule: string, variables: Map<string, string>,
  resolveSrcset?: (value: string) => string): string[] {
  const interpolated: string = interpolate(rule, variables);
  if (interpolated.trim().length === 0) return [];
  const alternatives: string[] = splitRule(interpolated, '||');
  for (const alternative of alternatives) {
    const values: string[] = evaluateJoin(scope, alternative, resolveSrcset);
    if (values.some((item: string): boolean => item.trim().length > 0)) return values;
  }
  return [];
}

function evaluateJoin(scope: HtmlNode[], alternative: string, resolveSrcset?: (value: string) => string): string[] {
  const parts: string[] = splitRule(alternative, '&&');
  const collected: string[] = [];
  for (const part of parts) {
    const parsed: ParsedRule = parseRule(part);
    const path: XPathPath | undefined = parsed.xpath;
    const nodes: HtmlNode[] = path ? evaluateXPath(scope, path) : applySteps(scope, parsed.steps);
    for (const node of nodes) {
      if (path?.text) {
        if (path.textDescendant) {
          const textValue: string = applyAccessor(node, 'text');
          if (textValue.trim().length > 0) collected.push(textValue);
        } else {
          for (const child of node.children) {
            if (!child.isElement() && child.text.trim().length > 0) collected.push(child.text.trim());
          }
        }
        continue;
      }
      if (path?.attribute !== undefined) {
        if (path.attributeDescendant) {
          const stack: HtmlNode[] = [node];
          while (stack.length > 0) {
            const current: HtmlNode | undefined = stack.pop();
            if (!current) continue;
            const attrVal: string = current.attr(path.attribute) ?? '';
            if (attrVal.trim().length > 0) collected.push(attrVal);
            for (let i: number = current.children.length - 1; i >= 0; i--) {
              if (current.children[i].isElement()) stack.push(current.children[i]);
            }
          }
        } else {
          const raw: string = node.attr(path.attribute) ?? '';
          const value: string = resolveSrcset && parsed.accessor === 'srcset' ? resolveSrcset(raw) : raw;
          if (value.trim().length > 0) collected.push(value);
        }
        continue;
      }
      const raw: string = applyAccessor(node, parsed.accessor);
      const value: string = resolveSrcset && parsed.accessor === 'srcset' ? resolveSrcset(raw) : raw;
      if (value.trim().length > 0) collected.push(value);
    }
  }
  return collected;
}

export function evaluateNodes(scope: HtmlNode[], rule: string, variables: Map<string, string>): HtmlNode[] {
  const interpolated: string = interpolate(rule, variables);
  const alternatives: string[] = splitRule(interpolated, '||');
  for (const alternative of alternatives) {
    let nodes: HtmlNode[] = scope.slice();
    for (const part of splitRule(alternative, '&&')) {
      const parsed: ParsedRule = parseRule(part);
      const path: XPathPath | undefined = parsed.xpath;
      if (!path) nodes = applySteps(nodes, parsed.steps);
      else if (path.text || path.attribute !== undefined) nodes = [];
      else nodes = evaluateXPath(nodes, path);
    }
    if (nodes.length > 0) return nodes;
  }
  return [];
}

function splitRule(rule: string, delimiter: string): string[] {
  if (!/@xpath:/i.test(rule)) return rule.split(delimiter);
  const parts: string[] = [];
  let start: number = 0;
  let quote: string = '';
  for (let index: number = 0; index < rule.length; index++) {
    const char: string = rule[index];
    if (quote.length > 0) {
      if (char === quote) quote = '';
    } else if (char === "'" || char === '"') {
      quote = char;
    } else if (rule.startsWith(delimiter, index)) {
      parts.push(rule.substring(start, index));
      start = index + delimiter.length;
      index = start - 1;
    }
  }
  parts.push(rule.substring(start));
  return parts;
}

interface XPathPredicate {
  readonly attribute?: string;
  readonly value?: string;
  readonly containsValue?: string;
  readonly position?: number;
}

interface XPathStep {
  readonly tag: string;
  readonly descendant: boolean;
  readonly predicates: XPathPredicate[];
}

interface XPathPath {
  readonly absolute: boolean;
  readonly steps: XPathStep[];
  readonly attribute?: string;
  readonly attributeDescendant?: boolean;
  readonly text?: boolean;
  readonly textDescendant?: boolean;
}

function parseXPath(path: string): XPathPath {
  const error: Error = new Error('XPath 不支持此路径语法');
  const absolute: boolean = path.startsWith('/');
  let remaining: string = path === '.' || path.startsWith('./') ? path.substring(1) : path;
  const steps: XPathStep[] = [];
  if (path === '.') return { absolute, steps };
  if (remaining.length === 0 || remaining.length > 4096) throw error;
  while (remaining.length > 0) {
    const descendant: boolean = remaining.startsWith('//');
    if (remaining.startsWith('/')) remaining = remaining.substring(descendant ? 2 : 1);
    if (remaining === 'text()') return { absolute, steps, text: true, textDescendant: descendant };
    const attribute: RegExpExecArray | null = /^@([A-Za-z_][\w.-]*)$/.exec(remaining);
    if (attribute) return { absolute, steps, attribute: attribute[1].toLowerCase(), attributeDescendant: descendant };
    const tag: RegExpExecArray | null = /^(\*|[A-Za-z_][\w.-]*)/.exec(remaining);
    if (!tag || steps.length >= 32) throw error;
    remaining = remaining.substring(tag[0].length);
    const predicates: XPathPredicate[] = [];
    while (remaining.startsWith('[')) {
      if (predicates.length >= 8) throw error;
      const positional: RegExpExecArray | null = /^\[\s*(\d+)\s*\]/.exec(remaining);
      if (positional) {
        const position: number = Number(positional[1]);
        if (!Number.isSafeInteger(position) || position <= 0) throw error;
        predicates.push({ position });
        remaining = remaining.substring(positional[0].length);
        continue;
      }
      const bracketEnd: number = remaining.indexOf(']');
      if (bracketEnd < 0) throw error;
      const bracketBody: string = remaining.substring(1, bracketEnd).trim();
      const clauses: string[] = bracketBody.split(/\s+and\s+/i);
      if (clauses.length === 0 || clauses.length > 8) throw error;
      for (const rawClause of clauses) {
        const clause: string = rawClause.trim();
        const containsPred: RegExpExecArray | null = /^contains\s*\(\s*@([A-Za-z_][\w.-]*)\s*,\s*(?:"([^"]*)"|'([^']*)')\s*\)$/.exec(clause);
        if (containsPred) {
          predicates.push({ attribute: containsPred[1].toLowerCase(), containsValue: containsPred[2] ?? containsPred[3] ?? '' });
          continue;
        }
        const predicate: RegExpExecArray | null = /^@([A-Za-z_][\w.-]*)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'))?$/.exec(clause);
        if (!predicate) throw error;
        predicates.push({ attribute: predicate[1].toLowerCase(), value: predicate[2] ?? predicate[3] });
      }
      remaining = remaining.substring(bracketEnd + 1);
    }
    steps.push({ tag: tag[0].toLowerCase(), descendant, predicates });
    if (remaining.length > 0 && !remaining.startsWith('/')) throw error;
  }
  return { absolute, steps };
}

function xpathRoot(node: HtmlNode): HtmlNode {
  let root: HtmlNode = node;
  while (root.parent) root = root.parent;
  return root;
}

function evaluateXPath(scope: HtmlNode[], path: XPathPath): HtmlNode[] {
  const roots: HtmlNode[] = path.absolute ? Array.from(new Set<HtmlNode>(scope.map(xpathRoot))) : scope;
  let current: HtmlNode[] = roots;
  let visits: number = 0;
  for (const step of path.steps) {
    const next: HtmlNode[] = [];
    const seen: Set<HtmlNode> = new Set<HtmlNode>();
    const positions: Map<HtmlNode, number[]> = new Map<HtmlNode, number[]>();
    for (const root of current) {
      const stack: HtmlNode[] = root.children.slice().reverse();
      while (stack.length > 0) {
        const node: HtmlNode | undefined = stack.pop();
        if (!node || !node.isElement() || seen.has(node)) continue;
        seen.add(node);
        if (++visits > 100000) throw new Error('XPath 路径查询超过节点上限');
        if ((step.tag === '*' || step.tag === node.tag) && matchesXPathPredicates(node, node.parent ?? root, step.predicates, positions)) {
          next.push(node);
        }
        if (step.descendant) {
          for (let index: number = node.children.length - 1; index >= 0; index--) stack.push(node.children[index]);
        }
      }
    }
    current = next;
    if (current.length === 0) break;
  }
  if (path.steps.length < 2 || current.length < 2) return current;
  const selected: Set<HtmlNode> = new Set<HtmlNode>(current);
  const ordered: HtmlNode[] = [];
  const stack: HtmlNode[] = roots.slice().reverse();
  const seen: Set<HtmlNode> = new Set<HtmlNode>();
  while (stack.length > 0 && selected.size > 0) {
    const node: HtmlNode | undefined = stack.pop();
    if (!node || seen.has(node)) continue;
    seen.add(node);
    if (++visits > 100000) throw new Error('XPath 路径查询超过节点上限');
    if (selected.delete(node)) ordered.push(node);
    for (let index: number = node.children.length - 1; index >= 0; index--) stack.push(node.children[index]);
  }
  return ordered;
}

function matchesXPathPredicates(node: HtmlNode, parent: HtmlNode, predicates: XPathPredicate[],
  positions: Map<HtmlNode, number[]>): boolean {
  for (let index: number = 0; index < predicates.length; index++) {
    const predicate: XPathPredicate = predicates[index];
    if (predicate.position !== undefined) {
      let counts: number[] | undefined = positions.get(parent);
      if (!counts) {
        counts = new Array<number>(predicates.length).fill(0);
        positions.set(parent, counts);
      }
      counts[index]++;
      if (counts[index] !== predicate.position) return false;
    } else if (predicate.attribute !== undefined) {
      const value: string | undefined = node.attr(predicate.attribute);
      if (value === undefined) return false;
      if (predicate.containsValue !== undefined) {
        if (!value.includes(predicate.containsValue)) return false;
      } else if (predicate.value !== undefined && value !== predicate.value) {
        return false;
      }
    }
  }
  return true;
}

export function evaluateText(scope: HtmlNode[], rule: string, variables: Map<string, string>,
  resolveSrcset?: (value: string) => string): string {
  return evaluateTexts(scope, rule, variables, resolveSrcset).join('\n').trim();
}

export function applySteps(scope: HtmlNode[], steps: RuleStep[]): HtmlNode[] {
  let current: HtmlNode[] = scope.slice();
  for (const step of steps) {
    const next: HtmlNode[] = [];
    if (step.kind === 'css') {
      for (const node of current) {
        for (const match of querySelectorAll(node, step.value)) next.push(match);
      }
    } else if (step.kind === 'index') {
      const parsed: number = Number.parseInt(step.value, 10);
      if (Number.isFinite(parsed) && current.length > 0) {
        const resolved: number = parsed < 0 ? current.length + parsed : parsed;
        if (resolved >= 0 && resolved < current.length) next.push(current[resolved]);
      }
    } else {
      for (const node of current) {
        for (const descendant of descendants(node)) {
          if (matchesLegacyStep(descendant, step)) next.push(descendant);
        }
      }
    }
    current = next;
    if (current.length === 0) break;
  }
  return current;
}

function matchesLegacyStep(node: HtmlNode, step: RuleStep): boolean {
  if (step.kind === 'class') return node.classes().includes(step.value);
  if (step.kind === 'id') return node.id() === step.value;
  if (step.kind === 'tag') return node.tag === step.value.toLowerCase();
  if (step.kind === 'text') return node.textContent().includes(step.value);
  return false;
}

function descendants(node: HtmlNode): HtmlNode[] {
  const result: HtmlNode[] = [];
  const walk = (current: HtmlNode): void => {
    for (const child of current.children) {
      if (child.isElement()) result.push(child);
      walk(child);
    }
  };
  walk(node);
  return result;
}

export function applyAccessor(node: HtmlNode, accessor: string): string {
  const name: string = accessor.trim();
  if (name.length === 0 || TEXT_ACCESSORS.includes(name)) {
    if (name === 'textNodes') return directText(node).trim();
    return collapseWhitespace(node.textContent());
  }
  if (HTML_ACCESSORS.includes(name)) return node.innerHtml();
  if (name === 'outerHtml') return node.outerHtml();
  const direct: string | undefined = node.attr(name.toLowerCase());
  if (direct !== undefined && direct.length > 0) return direct.trim();
  if (name.toLowerCase() === 'src' || name.toLowerCase() === 'url') {
    for (const candidate of IMAGE_ATTRIBUTES) {
      const value: string | undefined = node.attr(candidate);
      if (value !== undefined && value.trim().length > 0) return value.trim();
    }
  }
  return '';
}

function directText(node: HtmlNode): string {
  let value: string = '';
  for (const child of node.children) {
    if (!child.isElement()) value += child.text;
  }
  return value;
}

/** First usable image/address attribute on a node, used when a content rule matches elements directly. */
export function firstImageAttribute(node: HtmlNode): string {
  for (const candidate of IMAGE_ATTRIBUTES) {
    const value: string | undefined = node.attr(candidate);
    if (value !== undefined && value.trim().length > 0) return value.trim();
  }
  return '';
}

export function collapseWhitespace(value: string): string {
  return value.replace(/\s+/g, ' ').trim();
}
