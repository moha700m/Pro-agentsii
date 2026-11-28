import { describe, expect, it } from "vitest";
import { evaluate } from "../src/calc";

describe("calculator", () => {
  it("does arithmetic with precedence", () => {
    expect(evaluate("2 + 3 * 4")).toBe(14);
    expect(evaluate("(2 + 3) * 4")).toBe(20);
    expect(evaluate("2^10")).toBe(1024);
    expect(evaluate("2**3**2")).toBe(512);
    expect(evaluate("-3^2")).toBe(-9);
    expect(evaluate("15% * 200")).toBe(30);
    expect(evaluate("5!")).toBe(120);
    expect(evaluate("1,250 × 4 ÷ 2")).toBe(2500);
    expect(evaluate("٣ + ٤")).toBe(7);
  });
  it("supports functions and constants", () => {
    expect(evaluate("sqrt(144) + max(1, 7, 3)")).toBe(19);
    expect(evaluate("round(pi * 100)")).toBe(314);
  });
  it("rejects anything that is not math", () => {
    expect(() => evaluate("process.exit()")).toThrow();
    expect(() => evaluate("constructor")).toThrow();
    expect(() => evaluate("1/0")).toThrow();
    expect(() => evaluate("2 +")).toThrow();
  });
});
