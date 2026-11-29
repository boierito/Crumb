const path = require("node:path");
const run = require("./probe.cjs");
(async () => {
  const library = path.resolve(process.argv[2]);
  const result = await run(require(library));
  console.log("Node:", JSON.stringify(result));
  if (process.env.PROBE_PLAYWRIGHT) {
    const { webkit } = require(process.env.PROBE_PLAYWRIGHT);
    const browser = await webkit.launch({ headless: true });
    try {
      const page = await browser.newPage();
      await page.setContent("<html><body>ARM64 portability probe</body></html>");
      await page.addScriptTag({ path: library });
      await page.addScriptTag({ path: path.join(__dirname, "probe.cjs") });
      const result = await page.evaluate(() => globalThis.runARM64Probe(MUnicorn));
      console.log("WebKit:", JSON.stringify(result));
    } finally { await browser.close(); }
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
