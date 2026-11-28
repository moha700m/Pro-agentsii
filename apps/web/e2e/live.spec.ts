import { readFileSync } from "node:fs";
import { expect, test } from "@playwright/test";

// Live smoke against a real deployment with a real (free) model. Opt-in only:
//   LIVE=1 BASE=https://… LIVE_EMAIL=… LIVE_PASSWORD_FILE=… OPENROUTER_API_KEY=… LIVE_MODEL=…:free
const live = process.env.LIVE === "1";
const shots = process.env.SHOTS_DIR;
test.skip(!live, "live smoke is opt-in");
test.describe.configure({ mode: "serial" });

test("live: closed sign-ups, tool run and auto-team on a free model", async ({ page }, info) => {
  test.skip(info.project.name !== "desktop", "one viewport is enough for live");
  test.setTimeout(300_000);

  const denied = await page.request.post("/api/auth/sign-up/email", {
    data: { email: `intruder+${Date.now()}@example.com`, password: "correct-horse-battery", name: "x" },
  });
  expect([400, 403, 422]).toContain(denied.status());

  await page.goto("/sign-in");
  await page.getByPlaceholder(/الإيميل|Email/).fill(process.env.LIVE_EMAIL!);
  await page.getByPlaceholder(/كلمة المرور|Password/).fill(readFileSync(process.env.LIVE_PASSWORD_FILE!, "utf8").trim());
  await page.getByRole("button", { name: /دخول|Sign in/ }).click();
  await page.waitForURL("**/chat");

  const keys = await (await page.request.get("/api/keys")).json();
  if (!JSON.stringify(keys).includes("openrouter")) {
    const r = await page.request.post("/api/keys", { data: { provider: "openrouter", apiKey: process.env.OPENROUTER_API_KEY } });
    expect(r.ok()).toBeTruthy();
  }
  if (shots) {
    await page.goto("/settings/keys");
    await page.screenshot({ path: `${shots}/live-01-keys.png` });
  }

  await page.goto("/chat");
  await page.getByLabel(/النموذج|Model/).fill(process.env.LIVE_MODEL!);
  await page.getByPlaceholder(/اكتب رسالتك|Message agentsii/).fill("استخدم أداة الحاسبة واحسب 1234 × 56 ثم اذكر الناتج");
  await page.keyboard.press("Enter");
  const tool = page.getByTestId("tool-part").first();
  await expect(tool).toHaveAttribute("data-state", "output-available", { timeout: 120_000 });
  await expect(page.getByPlaceholder(/اكتب رسالتك|Message agentsii/)).toBeEnabled({ timeout: 120_000 });
  await page.waitForURL(/\/chat\/[0-9a-f-]{36}$/, { timeout: 120_000 });
  await expect(page.locator('[data-role="assistant"] .prose-chat').last()).toContainText(/69[,٬]?104|٦٩[,٬]?١٠٤/, { timeout: 30_000 });
  await page.waitForTimeout(2000);
  if (shots) await page.screenshot({ path: `${shots}/live-02-tool.png` });

  await page.goto("/chat");
  await page.getByLabel(/النموذج|Model/).fill(process.env.LIVE_MODEL!);
  await page.getByTestId("mode-team").click();
  await page.getByPlaceholder(/اكتب رسالتك|Message agentsii/).fill("خطط ونفذ بفريق: احسب 15% من 2400، واكتب جملتين عن فائدة الادخار");
  await page.keyboard.press("Enter");
  const team = page.getByTestId("team-card").last();
  // Members may call web_fetch, which waits on the approval gate: allow the first two, deny the rest.
  let decided = 0;
  const deadline = Date.now() + 240_000;
  while ((await team.getAttribute("data-status").catch(() => null)) !== "done") {
    if (Date.now() > deadline) throw new Error("team did not finish");
    const card = page.getByTestId("approval-card").first();
    if (await card.isVisible().catch(() => false)) {
      if (decided === 1 && shots) await page.screenshot({ path: `${shots}/live-03-team-approval.png` });
      await card.getByRole("button", { name: decided < 2 ? /اسمح|Allow/ : /ارفض|Deny/ }).click();
      decided++;
      await page.waitForTimeout(1500);
    } else await page.waitForTimeout(1000);
  }
  await expect(page.getByPlaceholder(/اكتب رسالتك|Message agentsii/)).toBeEnabled({ timeout: 120_000 });
  await page.waitForTimeout(2000);
  if (shots) await page.screenshot({ path: `${shots}/live-04-team.png` });
  await team.scrollIntoViewIfNeeded();
  if (shots) await page.screenshot({ path: `${shots}/live-05-team-card.png` });
});
