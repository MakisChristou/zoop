import { expect, test, type Page } from "@playwright/test";
import { readFile } from "node:fs/promises";
import type { WrappedRecap } from "../../src/wrappedCards";

const sample: WrappedRecap = {
  year: 2025,
  current_year: 2025,
  through: "2025-01-05",
  recorded_days: 4,
  calendar: [true, false, true, true, true],
  step_record: {
    date: "2025-01-04",
    steps: 18642,
    days: 4,
    series: [3000, null, 4000, 18642, 8500],
  },
  sleep: { mean_seconds: 26160, nights: 4 },
  training: { workouts: 3, days: 2, monthly: [3] },
};
async function useDownload(page: Page) {
  await page.addInitScript(() =>
    Object.defineProperty(navigator, "canShare", { value: () => false }),
  );
}
async function fixture(page: Page, shouldFail = () => false, recap = sample) {
  const reads: string[] = [];
  await page.route("**/v1/**", async (route) => {
    const path = new URL(route.request().url()).pathname;
    let body: unknown = [];
    if (path.endsWith("/me"))
      body = {
        account: { id: 1, email: "demo@example.test", is_admin: false },
        devices: ["DEMO"],
      };
    else if (path.endsWith("/profile")) body = { tz: "Asia/Tokyo" };
    else if (path.endsWith("/setup")) body = { available: false };
    else if (path.endsWith("/weight-goal"))
      body = { goal: null, summary: null };
    else if (path.includes("/wrapped/")) {
      reads.push(path);
      if (shouldFail())
        return route.fulfill({
          status: 503,
          json: { error: { message: "Try again" } },
        });
      body =
        path.endsWith("/current") || path.endsWith("/2025")
          ? recap
          : {
              ...sample,
              year: 2024,
              recorded_days: 0,
              calendar: [],
              step_record: null,
              sleep: null,
              training: null,
            };
    }
    return route.fulfill({ json: body });
  });
  await page.goto("/#Trends");
  await expect(
    page.getByRole("button", { name: "Zoop Wrapped" }),
  ).toBeVisible();
  await page.evaluate(() => {
    const policy = document.createElement("meta");
    policy.httpEquiv = "Content-Security-Policy";
    policy.content = "img-src 'self' data:";
    document.head.append(policy);
  });
  return reads;
}

test("private recap opens on demand, exports one PNG and returns focus", async ({
  page,
}) => {
  await useDownload(page);
  const reads = await fixture(page);
  expect(reads).toEqual([]);
  const launch = page.getByRole("button", { name: "Zoop Wrapped" });
  await launch.click();
  const dialog = page.getByRole("dialog", { name: "Zoop Wrapped" });
  await expect(
    dialog.getByRole("img", { name: /4 recorded days/ }),
  ).toBeVisible();
  await expect(
    dialog.getByRole("button", { name: "Next year" }),
  ).toBeDisabled();
  await page.keyboard.press("ArrowRight");
  await expect(
    dialog.getByRole("heading", { name: "Which day took you furthest?" }),
  ).toBeVisible();
  await expect(dialog.getByRole("link", { name: "Download card" })).toHaveCount(
    0,
  );
  await dialog.getByRole("button", { name: "Jan 4", exact: true }).click();
  await expect(
    dialog.getByText("You remembered.", { exact: true }),
  ).toBeVisible();
  await expect(dialog.getByRole("img", { name: /18,642/ })).toBeVisible();
  const download = page.waitForEvent("download");
  await dialog.getByRole("link", { name: "Download card" }).click();
  const file = await download;
  expect(file.suggestedFilename()).toBe("zoop-wrapped-2025-steps.png");
  const bytes = await readFile((await file.path())!);
  expect(bytes.subarray(1, 4).toString()).toBe("PNG");
  expect([bytes.readUInt32BE(16), bytes.readUInt32BE(20)]).toEqual([
    1080, 1380,
  ]);
  await dialog.getByRole("button", { name: "Next card" }).click();
  await expect(dialog.getByRole("img", { name: /7h 16m/ })).toBeVisible();
  await dialog.getByRole("button", { name: "Previous year" }).click();
  await expect(dialog.getByText("No recorded days in 2024.")).toBeVisible();
  await expect(dialog.getByRole("link", { name: "Download card" })).toHaveCount(
    0,
  );
  await page.keyboard.press("Escape");
  await expect(launch).toBeFocused();
  expect([...new Set(reads)]).toEqual([
    "/v1/devices/DEMO/wrapped/current",
    "/v1/devices/DEMO/wrapped/2024",
  ]);
});

test("recap retries and fits phones, tablets and wide desktops", async ({
  page,
}) => {
  let unavailable = true;
  const series = Array.from({ length: 365 }, (_, i) =>
    i % 5 === 1
      ? null
      : 2200 +
        Math.round(8500 * Math.abs(Math.sin(i * 3.86) * Math.cos(i / 17))),
  );
  series[152] = 18642;
  const recorded = series.filter((n) => n !== null).length;
  await fixture(page, () => unavailable, {
    ...sample,
    through: "2025-12-31",
    calendar: series.map((n) => n !== null),
    recorded_days: recorded,
    step_record: { steps: 18642, date: "2025-06-02", days: recorded, series },
  });
  await page.getByRole("button", { name: "Zoop Wrapped" }).click();
  await expect(page.getByRole("alert")).toContainText(
    "Couldn’t load your year.",
  );
  unavailable = false;
  await page.getByRole("button", { name: "Retry", exact: true }).click();
  const dialog = page.getByRole("dialog");
  await expect(
    dialog.getByRole("img", { name: /recorded days/ }),
  ).toBeVisible();
  await dialog.getByRole("button", { name: "Next card" }).click();
  await dialog.getByRole("button", { name: "Show record" }).click();
  await expect(
    dialog.getByRole("table").getByRole("rowheader", { name: "2025-06-02" }),
  ).toHaveCount(1);
  for (const width of [320, 390, 768, 1280, 2560]) {
    await page.setViewportSize({ width, height: 800 });
    expect(
      await dialog.evaluate((el) => el.scrollWidth <= el.clientWidth),
    ).toBe(true);
    await expect(
      dialog.getByRole("button", { name: "Next card" }),
    ).toBeInViewport();
    if (width === 390 || width === 1280)
      await page.screenshot({
        path: test.info().outputPath(`wrapped-web-${width}.png`),
      });
  }
  await page.setViewportSize({ width: 768, height: 900 });
  await page.emulateMedia({ reducedMotion: "reduce" });
  await page.evaluate(() => {
    document.documentElement.dir = "rtl";
    document.body.style.zoom = "2";
  });
  expect(await dialog.evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(
    true,
  );
});

test("touch swipe and native share use only the selected sleep card", async ({
  page,
}) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.addInitScript(() => {
    Object.defineProperty(navigator, "canShare", { value: () => true });
    Object.defineProperty(navigator, "share", {
      value: async (data: ShareData) => {
        document.documentElement.dataset.shared = data.files
          ?.map((f) => f.name)
          .join(",");
      },
    });
  });
  await fixture(page);
  await page.getByRole("button", { name: "Zoop Wrapped" }).click();
  const dialog = page.getByRole("dialog");
  await expect(dialog.getByRole("img")).toBeVisible();
  await dialog.getByRole("button", { name: "Next card" }).click();
  const cdp = await page.context().newCDPSession(page);
  await cdp.send("Emulation.setTouchEmulationEnabled", { enabled: true });
  await cdp.send("Input.dispatchTouchEvent", {
    type: "touchStart",
    touchPoints: [{ x: 285, y: 330 }],
  });
  await cdp.send("Input.dispatchTouchEvent", {
    type: "touchMove",
    touchPoints: [{ x: 110, y: 330 }],
  });
  await cdp.send("Input.dispatchTouchEvent", {
    type: "touchEnd",
    touchPoints: [],
  });
  await expect(dialog.getByRole("img", { name: /sleep rhythm/ })).toBeVisible();
  await dialog.getByRole("button", { name: "Share card" }).click();
  await expect(page.locator("html")).toHaveAttribute(
    "data-shared",
    "zoop-wrapped-2025-sleep.png",
  );
});

test("chapters can be visited out of order; replay resets the guess", async ({
  page,
}) => {
  await fixture(page);
  await page.getByRole("button", { name: "Zoop Wrapped" }).click();
  const dialog = page.getByRole("dialog");
  const chapters = dialog.getByRole("navigation", { name: "Wrapped chapters" });
  await chapters.getByRole("button", { name: "Steps" }).click();
  await dialog.getByRole("button", { name: "Jan 1", exact: true }).click();
  await expect(
    dialog.getByText("Here’s the record.", { exact: true }),
  ).toBeVisible();
  await chapters.getByRole("button", { name: "Training" }).click();
  await expect(
    dialog.getByRole("button", { name: "Replay Wrapped" }),
  ).toBeVisible();
  await chapters.getByRole("button", { name: "Steps" }).click();
  await expect(dialog.getByRole("img", { name: /18,642/ })).toBeVisible();
  await chapters.getByRole("button", { name: "Training" }).click();
  await dialog.getByRole("button", { name: "Replay Wrapped" }).click();
  await expect(chapters.getByRole("button", { name: "Year" })).toHaveAttribute(
    "aria-current",
    "step",
  );
  await chapters.getByRole("button", { name: "Steps" }).click();
  await expect(
    dialog.getByRole("button", { name: "Show record" }),
  ).toBeVisible();
});

test("tied records skip the quiz and reduced motion shows the complete poster", async ({
  page,
}) => {
  await page.emulateMedia({ reducedMotion: "reduce" });
  await fixture(page, () => false, {
    ...sample,
    step_record: {
      date: "2025-01-01",
      steps: 5000,
      days: 2,
      series: [5000, null, 5000],
    },
  });
  await page.getByRole("button", { name: "Zoop Wrapped" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByRole("button", { name: "Steps", exact: true }).click();
  await expect(dialog.getByRole("img", { name: /5,000/ })).toBeVisible();
  await expect(dialog.getByRole("button", { name: "Show record" })).toHaveCount(
    0,
  );
  expect(
    await dialog
      .locator(".wrapped-value")
      .evaluate((node) => getComputedStyle(node).animationName),
  ).toBe("none");
});

test("the compact Trends action opens all six chapters with the API's readings", async ({
  page,
}) => {
  await useDownload(page);
  await page.emulateMedia({ reducedMotion: "reduce" });
  await fixture(page, () => false, {
    ...sample,
    green_streak: {
      start: "2025-01-03",
      end: "2025-01-05",
      days: 3,
      calendar: ["low", null, "high", "high", "high"],
    },
    biggest_day: {
      date: "2025-01-04",
      load: 16.8,
      next_recovery: 79,
      sessions: [
        { kind: "resistance", seconds: 3000 },
        { kind: "walk", seconds: 1620 },
      ],
    },
    sleep: {
      mean_seconds: 26160,
      nights: 8,
      bedtimes: { weeknight_minute: 1390, weekend_minute: 27 },
    },
    training: {
      workouts: 3,
      days: 2,
      monthly: [3],
      busiest_month: 1,
      top_sports: [
        { kind: "resistance", seconds: 5400 },
        { kind: "walk", seconds: 1620 },
      ],
    },
  });
  const launch = page.getByRole("button", { name: "Zoop Wrapped" });
  for (const width of [320, 390, 768, 1280, 2560]) {
    await page.setViewportSize({ width, height: 800 });
    const box = (await launch.boundingBox())!;
    expect(box.height).toBeGreaterThanOrEqual(44);
    expect(box.width).toBeLessThan(110);
    expect(box.y + box.height).toBeLessThanOrEqual(
      (await page.locator(".period-row").boundingBox())!.y,
    );
    if (width === 390 || width === 1280)
      await page.screenshot({
        path: test.info().outputPath(`trends-${width}.png`),
      });
  }
  await page.setViewportSize({ width: 390, height: 844 });
  await launch.click();
  const dialog = page.getByRole("dialog");
  const chapters = dialog.getByRole("navigation", { name: "Wrapped chapters" });
  await expect(chapters.getByRole("button")).toHaveText([
    "Year",
    "Steps",
    "Sleep",
    "Streak",
    "Load",
    "Training",
  ]);
  for (const [chapter, readings, id] of [
    ["Streak", /3 days.*Jan 3.*Jan 5/, "streak"],
    ["Load", /16.8.*Strength training 50m.*Walk 27m.*79%/, "load"],
    [
      "Training",
      /Strength training 1h 30m.*Walk 27m.*Most workouts · January/,
      "training",
    ],
    ["Sleep", /23:10.*00:27/, "sleep"],
  ] as const) {
    await chapters.getByRole("button", { name: chapter, exact: true }).click();
    await expect(dialog.getByRole("img", { name: readings })).toBeVisible();
    await expect(
      dialog.getByRole("link", { name: "Download card" }),
    ).toHaveAttribute("download", `zoop-wrapped-2025-${id}.png`);
    await expect(
      dialog.getByRole("link", { name: "Download card" }),
    ).toBeInViewport({ ratio: 1 });
    await page.screenshot({ path: test.info().outputPath(`six-${id}.png`) });
  }
});
