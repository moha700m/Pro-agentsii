import { expect, test } from "@playwright/test";

const MOCK_URL = process.env.MOCK_URL ?? "http://127.0.0.1:4010/v1";
const shots = process.env.SHOTS_DIR;

test("sign up → add encrypted key → streaming chat → history in sidebar", async ({ page }, info) => {
  const email = `ui+${info.project.name}+${Date.now()}@agentsii.test`;
  await page.goto("/");
  if (shots) await page.screenshot({ path: `${shots}/${info.project.name}-01-landing.png` });
  await page.goto("/sign-up");
  await page.getByPlaceholder(/الاسم|Name/).fill("محمد");
  await page.getByPlaceholder(/الإيميل|Email/).fill(email);
  await page.getByPlaceholder(/كلمة المرور|Password/).fill("correct-horse-battery");
  await page.getByRole("button", { name: /إنشاء حساب|Create account/ }).click();
  await page.waitForURL("**/chat");

  await page.goto("/settings/keys");
  await page.getByLabel(/المزوّد|Provider/).selectOption("custom");
  await page.getByPlaceholder(/رابط الـ API|API base URL/).fill(MOCK_URL);
  await page.getByPlaceholder(/مفتاح API|API key/).fill("sk-mock-agentsii-test");
  await page.getByRole("button", { name: /حفظ|Save/ }).click();
  await expect(page.getByTestId("key-row")).toContainText("••••test");
  if (shots) await page.screenshot({ path: `${shots}/${info.project.name}-02-keys.png` });

  await page.goto("/chat");
  await page.getByLabel(/النموذج|Model/).fill("mock-fast");
  await page.getByPlaceholder(/اكتب رسالتك|Message agentsii/).fill("السلام عليكم");
  await page.keyboard.press("Enter");
  const reply = page.locator('[data-role="assistant"]').last();
  await expect(reply).toContainText("السلام عليكم", { timeout: 20_000 });
  await expect(reply).toContainText("كلمة كلمة");
  await page.waitForURL(/\/chat\/[0-9a-f-]{36}$/);
  if (shots) await page.screenshot({ path: `${shots}/${info.project.name}-03-chat.png` });

  await page.reload();
  await expect(page.locator('[data-role="assistant"]')).toHaveCount(1);
  if (info.project.name === "desktop") await expect(page.getByRole("navigation")).toContainText("السلام عليكم");
});

test("a rejected key shows a clear localized error and keeps the screen", async ({ page }, info) => {
  test.skip(info.project.name !== "desktop", "one viewport is enough");
  await page.goto("/sign-up");
  await page.getByPlaceholder(/الإيميل|Email/).fill(`bad+${Date.now()}@agentsii.test`);
  await page.getByPlaceholder(/كلمة المرور|Password/).fill("correct-horse-battery");
  await page.getByRole("button", { name: /إنشاء حساب|Create account/ }).click();
  await page.waitForURL("**/chat");
  await page.goto("/settings/keys");
  await page.getByLabel(/المزوّد|Provider/).selectOption("custom");
  await page.getByPlaceholder(/رابط الـ API|API base URL/).fill(MOCK_URL);
  await page.getByPlaceholder(/مفتاح API|API key/).fill("sk-wrong-key-0000");
  await page.getByRole("button", { name: /حفظ|Save/ }).click();
  await expect(page.getByTestId("key-row")).toBeVisible();
  await page.goto("/chat");
  await page.getByLabel(/النموذج|Model/).fill("mock-fast");
  await page.getByPlaceholder(/اكتب رسالتك|Message agentsii/).fill("hi");
  await page.keyboard.press("Enter");
  await expect(page.getByTestId("chat-error")).toContainText("المزوّد رفض المفتاح");
});
