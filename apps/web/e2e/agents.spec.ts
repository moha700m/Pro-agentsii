import { expect, test, type Page } from "@playwright/test";

const MOCK_URL = process.env.MOCK_URL ?? "http://127.0.0.1:4010/v1";
const shots = process.env.SHOTS_DIR;

async function setup(page: Page, tag: string) {
  await page.goto("/sign-up");
  await page.getByPlaceholder(/الاسم|Name/).fill("محمد");
  await page.getByPlaceholder(/الإيميل|Email/).fill(`${tag}+${Date.now()}@agentsii.test`);
  await page.getByPlaceholder(/كلمة المرور|Password/).fill("correct-horse-battery");
  await page.getByRole("button", { name: /إنشاء حساب|Create account/ }).click();
  await page.waitForURL("**/chat");
  await page.goto("/settings/keys");
  await page.getByLabel(/المزوّد|Provider/).selectOption("custom");
  await page.getByPlaceholder(/رابط الـ API|API base URL/).fill(MOCK_URL);
  await page.getByPlaceholder(/مفتاح API|API key/).fill("sk-mock-agentsii-test");
  await page.getByRole("button", { name: /حفظ|Save/ }).click();
  await expect(page.getByTestId("key-row")).toBeVisible();
  await page.goto("/chat");
  await page.getByLabel(/النموذج|Model/).fill("mock-fast");
}

async function say(page: Page, text: string) {
  await page.getByPlaceholder(/اكتب رسالتك|Message agentsii/).fill(text);
  await page.keyboard.press("Enter");
}

test("agent uses a tool, asks approval for an external tool, and auto-team runs", async ({ page }, info) => {
  await setup(page, `agents-${info.project.name}`);

  await say(page, "احسب ١٢ في ٧");
  const tool = page.getByTestId("tool-part").first();
  await expect(tool).toHaveAttribute("data-state", "output-available", { timeout: 20_000 });
  await expect(page.locator('[data-role="assistant"]').last()).toContainText("84");
  await page.waitForURL(/\/chat\/[0-9a-f-]{36}$/);
  await expect(page.getByPlaceholder(/اكتب رسالتك|Message agentsii/)).toBeEnabled();
  if (shots) await page.screenshot({ path: `${shots}/${info.project.name}-04-tool.png` });

  await say(page, "اجلب صفحة الاختبار");
  const card = page.getByTestId("approval-card");
  await expect(card).toBeVisible({ timeout: 20_000 });
  if (shots) await page.screenshot({ path: `${shots}/${info.project.name}-05-approval.png` });
  await card.getByRole("button", { name: /اسمح|Allow/ }).click();
  await expect(page.getByTestId("approval-decided").last()).toBeVisible({ timeout: 20_000 });
  await expect(page.locator('[data-role="assistant"]').last()).toContainText("falcon", { timeout: 20_000 });

  await page.goto("/chat");
  await page.getByLabel(/النموذج|Model/).fill("mock-fast");
  await page.getByTestId("mode-team").click();
  await say(page, "خطط ونفذ: احسب 12*7 واكتب فقرة");
  const team = page.getByTestId("team-card").last();
  await expect(team).toHaveAttribute("data-status", "done", { timeout: 30_000 });
  await expect(page.locator('[data-role="assistant"]').last()).toContainText("الخلاصة");
  if (shots) await page.screenshot({ path: `${shots}/${info.project.name}-06-team.png`, fullPage: false });

  await page.reload();
  await expect(page.getByTestId("team-card")).toHaveAttribute("data-status", "done");
});

test("settings: agents, skills, MCP and app tokens", async ({ page }, info) => {
  test.skip(info.project.name !== "desktop", "one viewport is enough");
  await setup(page, "settings");
  await page.goto("/settings/skills");
  await page.getByPlaceholder(/الاسم|Name/).fill("لهجة سعودية");
  await page.getByPlaceholder(/التعليمات|Instructions/).fill("جاوب باللهجة السعودية دائماً.");
  await page.getByRole("button", { name: /حفظ|Save/ }).click();
  await expect(page.getByText("لهجة سعودية")).toBeVisible();

  await page.goto("/settings/agents");
  await page.getByPlaceholder(/الاسم|Name/).fill("الباحث");
  await page.getByPlaceholder(/التعليمات|Instructions/).fill("ابحث بدقة واذكر المصدر.");
  await page.getByRole("button", { name: "web_fetch" }).click();
  await page.getByRole("button", { name: "لهجة سعودية" }).click();
  await page.getByRole("button", { name: /حفظ|Save/ }).click();
  await expect(page.getByTestId("agent-row")).toContainText("الباحث");
  if (shots) await page.screenshot({ path: `${shots}/desktop-07-agents.png` });

  await page.goto("/settings/mcp");
  await page.getByPlaceholder(/الاسم|Name/).fill("mock");
  await page.getByPlaceholder("https://example.com/mcp").fill(MOCK_URL.replace(/\/v1$/, "/mcp"));
  await page.getByRole("button", { name: /اتصال|Connect/ }).click();
  await expect(page.getByTestId("mcp-row")).toContainText("echo");
  if (shots) await page.screenshot({ path: `${shots}/desktop-08-mcp.png` });

  await page.goto("/settings/tokens");
  await page.getByPlaceholder("iPhone").fill("iPhone");
  await page.getByRole("button", { name: /حفظ|Save/ }).click();
  await expect(page.getByTestId("fresh-token")).toContainText("agsk_");
  await page.getByTestId("fresh-token").locator("code").evaluate((el) => { el.textContent = "agsk_••••••••••••••••"; });
  if (shots) await page.screenshot({ path: `${shots}/desktop-09-tokens.png` });

  await page.goto("/chat");
  await expect(page.getByLabel(/الوكيل|Agent/)).toContainText("الباحث");
});
