import { expect, test } from "@playwright/test";

const TEST_EMAIL = process.env.TEST_EMAIL ?? "test@budget.local";
const TEST_PASSWORD = process.env.TEST_PASSWORD ?? "Password1234!";

test("an account whose email differs from the invited one cannot join the space", async ({ page }) => {
  await page.goto("/login");
  await page.getByLabel(/email/i).fill(TEST_EMAIL);
  await page.getByLabel(/mot de passe|password/i).fill(TEST_PASSWORD);
  await page.getByRole("button", { name: /connexion|se connecter|login|sign in/i }).click();
  await expect(page).toHaveURL(/dashboard/);

  // Crée un espace partagé (le cookie d'espace actif est posé par la réponse) puis
  // invite une adresse qui n'est PAS celle du compte connecté.
  const created = await page.request.post("/api/spaces", { data: { name: `E2E invite ${Date.now()}` } });
  expect(created.ok()).toBeTruthy();
  const invited = await page.request.post("/api/invitations", {
    data: { email: `autre-${Date.now()}@example.com` },
  });
  expect(invited.ok()).toBeTruthy();
  const { inviteLink } = (await invited.json()) as { inviteLink: string };

  await page.goto(new URL(inviteLink).pathname);
  await page.getByRole("button", { name: /rejoindre l'espace|join the space/i }).click();

  await expect(page).toHaveURL(/\/invite\/.+\?error=1/);
  await expect(page.getByText(/impossible de rejoindre|unable to join/i)).toBeVisible();
});
