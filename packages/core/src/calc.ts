/**
 * Safe arithmetic evaluator for the `calculator` tool.
 * A tiny recursive-descent parser: no eval, no identifiers beyond a fixed whitelist.
 */
const FUNCS: Record<string, (...a: number[]) => number> = {
  sqrt: Math.sqrt, cbrt: Math.cbrt, abs: Math.abs, round: Math.round, floor: Math.floor, ceil: Math.ceil,
  sin: Math.sin, cos: Math.cos, tan: Math.tan, asin: Math.asin, acos: Math.acos, atan: Math.atan,
  ln: Math.log, log: Math.log10, log2: Math.log2, exp: Math.exp, min: Math.min, max: Math.max, pow: Math.pow,
};
const CONSTS: Record<string, number> = { pi: Math.PI, e: Math.E };

export class CalcError extends Error {}

export function evaluate(expression: string): number {
  const src = expression.replace(/[×]/g, "*").replace(/[÷]/g, "/").replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x660)).replace(/(\d),(?=\d{3}(?!\d))/g, "$1");
  if (src.length > 500) throw new CalcError("expression too long");
  let i = 0;
  const peek = () => src[i];
  const skip = () => { while (i < src.length && /\s/.test(src[i]!)) i++; };
  const eat = (c: string) => { skip(); if (src[i] === c) { i++; return true; } return false; };

  function primary(): number {
    skip();
    const c = peek();
    if (c === "(") { i++; const v = expr(); if (!eat(")")) throw new CalcError("missing )"); return v; }
    if (c && /[0-9.]/.test(c)) {
      const m = /^(\d+\.?\d*|\.\d+)(e[+-]?\d+)?/i.exec(src.slice(i));
      if (!m) throw new CalcError("bad number");
      i += m[0].length;
      return Number(m[0]);
    }
    if (c && /[a-z]/i.test(c)) {
      const m = /^[a-z][a-z0-9]*/i.exec(src.slice(i))!;
      const name = m[0].toLowerCase();
      i += m[0].length;
      if (name in CONSTS) return CONSTS[name]!;
      const fn = FUNCS[name];
      if (!fn) throw new CalcError(`unknown name: ${name}`);
      if (!eat("(")) throw new CalcError(`${name} needs (`);
      const args = [expr()];
      while (eat(",")) args.push(expr());
      if (!eat(")")) throw new CalcError("missing )");
      return fn(...args);
    }
    throw new CalcError(`unexpected ${c ?? "end"}`);
  }
  function postfix(): number {
    let v = primary();
    for (;;) {
      skip();
      if (src[i] === "!") { i++; if (v < 0 || v > 170 || !Number.isInteger(v)) throw new CalcError("bad factorial"); let r = 1; for (let k = 2; k <= v; k++) r *= k; v = r; }
      else if (src[i] === "%") { i++; v = v / 100; }
      else return v;
    }
  }
  function unary(): number {
    if (eat("-")) return -unary();
    if (eat("+")) return unary();
    return power();
  }
  function power(): number {
    const base = postfix();
    if (eat("^")) return Math.pow(base, unary());
    skip();
    if (src.startsWith("**", i)) { i += 2; return Math.pow(base, unary()); }
    return base;
  }
  function term(): number {
    let v = unary();
    for (;;) {
      skip();
      if (src[i] === "*" && src[i + 1] !== "*") { i++; v *= unary(); }
      else if (src[i] === "/") { i++; v /= unary(); }
      else return v;
    }
  }
  function expr(): number {
    let v = term();
    for (;;) {
      if (eat("+")) v += term();
      else if (eat("-")) v -= term();
      else return v;
    }
  }
  const v = expr();
  skip();
  if (i < src.length) throw new CalcError(`unexpected ${src[i]}`);
  if (!Number.isFinite(v)) throw new CalcError("result is not finite");
  return v;
}
