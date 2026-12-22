const fs = require("node:fs");
const path = require("node:path");
const { chromium } = require("playwright-core");

async function printReader() {
    const input = process.argv[2] && path.resolve(process.argv[2]);
    if (!input) throw new Error("Give the folder containing the versioned HTML reader.");
    const html = fs.readFileSync(path.join(input, "index.html"), "utf8");
    const canonical = html.match(/<link rel="canonical" href="([^"]+)"/)?.[1];
    const edition = canonical?.match(/\/(\d+\.\d+\.\d+)\/$/)?.[1];
    if (!edition) throw new Error("Export a versioned reader before printing.");

    const browser = await chromium.launch({
        executablePath: process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE,
        headless: true,
    });
    try {
        const page = await browser.newPage({ viewport: { width: 1280, height: 900 } });
        const base = new URL(canonical);
        // Serve local files at their public URL so the PDF links work online.
        await page.route("**/*", async route => {
            const url = new URL(route.request().url());
            if (url.origin !== base.origin || !url.pathname.startsWith(base.pathname)) return route.abort();
            const name = decodeURIComponent(url.pathname.slice(base.pathname.length)) || "index.html";
            const asset = path.resolve(input, name);
            if (!asset.startsWith(input + path.sep) || !fs.existsSync(asset)) return route.abort();
            return route.fulfill({ path: asset });
        });
        await page.goto(canonical);
        await page.waitForFunction(() => document.documentElement.dataset.diagrams === "ready");
        const status = await page.evaluate(async () => {
            const images = Array.from(document.images);
            for (const image of images) image.loading = "eager";
            await Promise.allSettled(images.map(image => image.decode()));
            const brokenImages = images.filter(image => !image.naturalWidth).map(image => image.src);
            const diagrams = [...document.querySelectorAll(".mermaid")];
            const brokenDiagrams = diagrams.filter(diagram => !diagram.querySelector("svg") ||
                diagram.querySelector("svg[aria-roledescription='error']"));
            const links = [...document.querySelectorAll('a[href^="#"]')];
            const brokenAnchors = [...new Set(links.map(link => link.hash.slice(1))
                .filter(anchor => !document.getElementById(anchor)))];
            for (const details of document.querySelectorAll("main details")) details.open = true;
            return { articles: document.querySelectorAll("article").length, images: images.length,
                diagrams: diagrams.length, brokenImages, brokenDiagrams: brokenDiagrams.length, brokenAnchors };
        });
        console.log(JSON.stringify(status, null, 2));
        if (status.brokenImages.length || status.brokenDiagrams || status.brokenAnchors.length) {
            throw new Error("The versioned reader contains broken assets or chapter links.");
        }
        const output = path.join(input, `starfall-command-book-${edition}.pdf`);
        await page.pdf({ path: output, printBackground: true, preferCSSPageSize: true, tagged: true, outline: true });
        console.log(output);
    } finally {
        await browser.close();
    }
}

printReader().catch(error => {
    console.error(error);
    process.exitCode = 1;
});
