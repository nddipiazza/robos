const fs = require("node:fs");
const path = require("node:path");
const { Marked } = require("marked");
const { inject } = require("../../../plugins/robos/skills/hoaac-publish/scripts/publish.cjs");
const { outdated } = require("../../../plugins/robos/skills/hoaac-review/scripts/review.cjs");

const book = __dirname;
const destination = process.argv[2] && path.resolve(process.argv[2]);
if (!destination || destination === book || destination.startsWith(book + path.sep)) {
    throw new Error("Give an output directory outside the manuscript folder.");
}

const toc = "table-of-contents.md";
const edition = process.argv[3];
if (edition && !/^\d+\.\d+\.\d+$/.test(edition)) {
    throw new Error("The edition must be a version such as 0.0.1.");
}
const releaseRoot = edition && `https://rowbose.com/books/starfall-command/${edition}/`;
const repository = path.resolve(book, "../../..");
const sourceRoot = "https://github.com/nddipiazza/robos";
const pdfName = edition && `starfall-command-book-${edition}.pdf`;
const overview = fs.readFileSync(path.join(book, toc), "utf8");
const entries = [...new Set(
    [...overview.matchAll(/\]\(([^()#:\s]+\.md)\)/g)].map(match => match[1]),
)];
const chapters = new Set([toc, ...entries]);
const record = JSON.parse(fs.readFileSync(path.join(book, "hoaac.json"), "utf8"));
const changed = outdated(record, book);
if (changed.length) {
    throw new Error(`Changed since a person reviewed them: ${changed.map(section => section.id).join(", ")}. Run the hoaac-review check.`);
}
const title = "Building a StarCraft II–Style RTS in Godot 4";

const slug = text => text.toLowerCase()
    .replace(/<[^>]+>/g, "")
    .replace(/[^\p{L}\p{N}\s_-]/gu, "")
    .replace(/\s/g, "-");
const chapterId = file => file === toc ? "contents" : slug(file.slice(0, -3).replaceAll("/", "-"));
const escape = text => String(text).replace(/[&<>"']/g, character => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
})[character]);

function hrefFor(page, href) {
    if (/^[a-z][a-z\d+.-]*:/i.test(href) || href.startsWith("//")) return href;

    const [filename, fragment] = href.split("#", 2);
    const pageDir = path.posix.dirname(page);
    if (!filename) return "#" + chapterId(page) + "--" + fragment;

    const source = path.posix.normalize(path.posix.join(pageDir, decodeURI(filename)));
    if (chapters.has(source)) {
        return "#" + chapterId(source) + (fragment ? "--" + fragment : "");
    }
    if (source.startsWith("images/") && !source.endsWith("/")) return encodeURI(source);

    const absolute = path.resolve(book, source);
    const repositoryPath = path.relative(repository, absolute).split(path.sep).join("/");
    if (repositoryPath === ".." || repositoryPath.startsWith("../") || path.isAbsolute(repositoryPath)) {
        throw new Error(`${page} links outside the repository`);
    }
    if (!fs.existsSync(absolute)) throw new Error(`${page} links to missing file ${source}`);
    const kind = fs.statSync(absolute).isDirectory() ? "tree" : "blob";
    return `${sourceRoot}/${kind}/main/${encodeURI(repositoryPath)}` + (fragment ? "#" + fragment : "");
}

function render(page, markdown, scope = chapterId(page)) {
    const used = new Map();
    const parser = new Marked({ renderer: {
        heading(token) {
            const label = this.parser.parseInline(token.tokens);
            const base = slug(token.text);
            const duplicate = used.get(base) ?? 0;
            used.set(base, duplicate + 1);
            const id = scope + "--" + base + (duplicate ? "-" + duplicate : "");
            return '<h' + token.depth + ' id="' + escape(id) + '">' + label + '</h' + token.depth + '>\n';
        },
        link(token) {
            const href = escape(hrefFor(page, token.href));
            const label = this.parser.parseInline(token.tokens);
            if (token.href.endsWith(".wav")) {
                const audioHref = edition ? escape(new URL(token.href, releaseRoot).href) : href;
                return '<span class="audio"><a href="' + audioHref + '">' + label + '</a><audio controls preload="none" src="' + href + '"></audio></span>';
            }
            const labelTitle = token.title ? ' title="' + escape(token.title) + '"' : "";
            return '<a href="' + href + '"' + labelTitle + '>' + label + '</a>';
        },
        image(token) {
            const src = escape(hrefFor(page, token.href));
            return '<img loading="lazy" src="' + src + '" alt="' + escape(token.text) + '">';
        },
        code(token) {
            const kind = (token.lang ?? "").split(/\s/)[0];
            if (kind === "mermaid") return '<pre class="mermaid">' + escape(token.text) + "</pre>\n";
            return '<pre><code class="language-' + escape(kind) + '">' + escape(token.text) + "</code></pre>\n";
        },
    } });
    return parser.parse(markdown);
}

const styles = [
    ":root{--paper:#fcfaf5;--ink:#1b2930;--subtle:#4a6069;--line:#d4ddd8;--accent:#075b58;--code:#edf1ef;color-scheme:light}",
    "*{box-sizing:border-box}body{margin:0;background:var(--paper);color:var(--ink);font:18px/1.65 Georgia,Cambria,serif}",
    "a{color:var(--accent);text-underline-offset:.18em}a:focus-visible,summary:focus-visible{outline:3px solid #0c7b78;outline-offset:3px}",
    ".skip{position:absolute;left:1rem;top:-5rem;background:#fff;padding:.5rem}.skip:focus{top:1rem;z-index:5}",
    "header{background:#132d33;color:#f6fbf6;padding:2.5rem clamp(1rem,5vw,5rem);font:700 1.04rem/1.5 system-ui,sans-serif}",
    "header a{color:inherit;text-decoration:none}.layout{max-width:1480px;margin:auto;padding:2.5rem clamp(1rem,4vw,4rem);display:grid;grid-template-columns:minmax(14rem,18rem) minmax(0,1fr);gap:clamp(2rem,5vw,6rem)}",
    ".edition-links{display:flex;flex-wrap:wrap;align-items:center;gap:.5rem 1.2rem;margin-top:.6rem;font-size:.87rem;font-weight:500}.edition-links a{text-decoration:underline}.edition-links strong{color:#a7e8cf}",
    ".cover{display:none}",
    "nav{align-self:start;position:sticky;top:1.5rem;max-height:calc(100vh - 3rem);overflow:auto;border-right:1px solid var(--line);padding-right:1rem;font:15px/1.55 system-ui,sans-serif}",
    "nav h3{font-size:1.02rem;margin:1.15rem 0 .6rem}nav ol,nav ul{padding-left:1.55rem;margin:.25rem 0 1.1rem}nav li{margin:.25em 0}nav p{margin:.6rem 0}nav p a{text-decoration:none}nav a:hover{text-decoration:underline}",
    "summary{cursor:pointer;font-family:system-ui,sans-serif}nav>details>summary{font-weight:700}",
    "main{width:100%;max-width:860px}article{padding:1rem 0 3rem;border-bottom:1px solid var(--line);scroll-margin-top:1rem}",
    "h1,h2,h3,h4,h5,h6{line-height:1.2;font-family:system-ui,sans-serif;scroll-margin-top:1.3rem}",
    "h1{font-family:Georgia,Cambria,serif;font-size:clamp(2.25rem,5vw,3.6rem);font-weight:700;letter-spacing:-.035em;margin:1rem 0 1.2rem}",
    "#contents h1{font-size:clamp(2.6rem,6vw,4.25rem)}h2{font-size:1.52rem;letter-spacing:-.022em;margin-top:2em}h3{font-size:1.2rem;margin-top:1.8em}",
    "p{margin:.75rem 0 1.15rem}li{padding-left:.16em;margin:.35rem 0}blockquote{margin-left:0;padding-left:1rem;border-left:3px solid var(--accent);color:var(--subtle)}",
    "img{max-width:100%;height:auto;display:block;margin:1.35rem auto;border:1px solid var(--line);border-radius:.28rem}img+img{margin-top:1.65rem}",
    ".annotated-shot{margin:1.4rem 0;break-inside:avoid}.shot-frame{position:relative}.shot-frame img{width:100%;margin:0}.shot-marker{position:absolute;left:var(--x);top:var(--y);width:var(--w);height:var(--h);transform:translate(-50%,-50%);border:2px solid #fff3a8;border-radius:50%;box-shadow:0 0 0 1px #10282c,inset 0 0 0 1px #10282c;pointer-events:none}.shot-marker b{position:absolute;top:0;left:0;transform:translate(-45%,-45%);display:grid;place-items:center;width:1.55em;height:1.55em;border-radius:50%;border:1px solid #132d33;background:#fff3a8;color:#132d33;font:700 .83rem/1 system-ui,sans-serif}.annotated-shot figcaption{margin-top:.55rem;font-size:.91em;color:var(--subtle)}.annotated-shot figcaption p{margin:.4em 0}.annotated-shot figcaption ol{margin:.25em 0;padding-left:1.5em}.annotated-shot figcaption li{margin:.2em 0}.annotated-shot figcaption a{white-space:nowrap}",
    "@media print{[id='14b-shaders'] pre{break-inside:avoid}}",
    ".shot-pair{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:.65rem}.shot-pair .shot-label{margin:0 0 .35rem;font:600 .82rem/1.35 system-ui,sans-serif}@media screen and (max-width:560px){.shot-pair{grid-template-columns:1fr}}",
    "table{display:block;max-width:100%;overflow:auto;border-collapse:collapse;margin:1.3rem 0;font:15px/1.55 system-ui,sans-serif}th,td{text-align:left;padding:.66rem .85rem;border:1px solid var(--line);vertical-align:top}th{background:#e8efeb}",
    "pre{overflow:auto;padding:1.1rem 1.3rem;background:var(--code);border:1px solid var(--line);border-radius:.35rem;font-size:.86rem;line-height:1.55;tab-size:4}",
    "pre code,code{font-family:Consolas,'Liberation Mono',monospace}p code,li code,td code{background:#eaf0ed;padding:.08em .25em;border-radius:.2rem;overflow-wrap:anywhere;font-size:.87em}",
    ".mermaid{background:white;text-align:center}.mermaid svg{max-width:100%;height:auto}audio{display:block;width:min(18rem,100%);height:2.5rem;margin:.3rem 0 .45rem}.audio{display:inline-block;vertical-align:middle;min-width:10rem}",
    "main details{padding:.55rem 1rem;background:#f2f4ed;border:1px solid var(--line);margin:1rem 0}footer{margin:2rem 0;color:var(--subtle);font:15px system-ui,sans-serif}",
    "@media(max-width:830px){.layout{display:block;padding-top:1.45rem}nav{position:static;max-height:21rem;padding:.2rem 1rem .6rem 0;border-right:0;border-bottom:1px solid var(--line)}article{padding-bottom:2rem}}",
    "@page{size:A4;margin:16mm 17mm 18mm;@bottom-center{content:counter(page);color:#4a6069;font:9pt system-ui}}",
    "@page cover{@bottom-center{content:none}}",
    "@media print{header,nav,footer,.skip{display:none}.layout{display:block;padding:0}main{max-width:none}.cover{display:block;page:cover;break-after:page;padding-top:20mm}.cover h1{font-size:43pt;max-width:165mm;margin:8mm 0}.cover p{font-size:15pt}.cover .cover-meta{font:700 11pt system-ui;color:var(--accent);letter-spacing:.06em}.cover img{margin:12mm 0 6mm;width:100%;box-shadow:none}article{break-before:page;border:none;padding:0}article:first-of-type{break-before:auto}body{background:white;font-size:10.5pt;line-height:1.48}h1{font-size:28pt}h2{margin-top:1.35em;font-size:16pt}h3{margin-top:1.15em;font-size:12pt}p,li{orphans:3;widows:3}pre{font-size:8pt;padding:3mm;white-space:pre-wrap;overflow:visible;overflow-wrap:anywhere}a{color:var(--accent)}img{max-height:183mm;object-fit:contain}img,tr,.mermaid{break-inside:avoid}h1,h2,h3,h4,summary{break-after:avoid}table{display:table;width:100%;overflow:visible;font-size:9pt}thead{display:table-header-group}th,td{padding:2mm 2.5mm;overflow-wrap:anywhere}main details{background:white;padding:0;border:0}.mermaid svg{max-height:180mm}audio{display:none}.audio{min-width:0}}",
].join("\n");

const partList = overview.slice(overview.indexOf("## Part I"));
const navigation = "[Before you start](00-before-you-start.md)\n\n" + partList
    .replace(/^## /gm, "### ")
    .replace(/(\*\*\[[^\]]+\]\([^)]+\)\*\*) — [^\r\n]+/g, "$1");
const reading = [toc, ...entries].map(file => {
    const markdown = file === toc ? overview : fs.readFileSync(path.join(book, file), "utf8");
    return '<article id="' + chapterId(file) + '">' + render(file, markdown) + '</article>';
}).join("\n");
const cover = edition ? [
    '<section class="cover" aria-label="Cover">',
    '<p class="cover-meta">ROBOS BOOKS · EDITION ' + edition + '</p>',
    '<h1>Building a<br>StarCraft II–Style RTS<br>in Godot 4</h1>',
    '<p>A hands-on guide, built around Starfall Command</p>',
    '<img src="images/relay-01-ready.webp" alt="Starfall Command’s Relay Approach battlefield">',
    '<p class="cover-meta">COMPLETELY FREE</p>',
    '<p><a href="' + releaseRoot + '">Read this edition online</a></p>',
    '</section>',
].join("\n") : "";
const shareImage = "https://rowbose.com/assets/human-origin/starfall-book-og.jpg";
const shareTags = [
    ["og:type", "book"], ["og:site_name", "RobOS"], ["og:title", title], ["og:url", releaseRoot],
    ["og:description", "A free Godot 4 book made with AI, with every prompt its author sent."],
    ["og:image", shareImage], ["og:image:width", "1200"], ["og:image:height", "630"],
    ["og:image:alt", "The book’s title beside a Starfall Command battle, with the author’s note to the AI: confusing. fix it."],
].map(([name, content]) => '<meta property="' + name + '" content="' + escape(content) + '">').join("") + '<meta name="twitter:card" content="summary_large_image">';
const layout = [
    '<!doctype html><html lang="en"><head><meta charset="utf-8">',
    '<meta name="viewport" content="width=device-width, initial-scale=1">',
    '<title>' + escape(title) + (edition ? ' · ' + edition : '') + '</title>',
    edition ? '<meta name="description" content="A completely free, hands-on Godot 4 guide to building a real-time strategy game and extending Starfall Command."><link rel="canonical" href="' + releaseRoot + '">' + shareTags : '',
    '<style>' + styles + '</style></head><body>',
    '<a class="skip" href="#reader">Skip to the book</a>',
    '<header><a href="#contents">' + escape(title) + '</a>',
    '<div class="edition-links">',
    edition ? '<strong>Completely Free</strong><span>Edition ' + edition + '</span><a href="' + pdfName + '">Download PDF</a><a href="https://rowbose.com/books/">RobOS Books</a>' : '',
    '<!-- hoaac:button --></div>',
    '</header>',
    '<div class="layout"><nav aria-label="Chapters"><details open><summary>Chapters</summary>',
    render(toc, navigation, "navigation"),
    '</details></nav><main id="reader">' + cover + reading,
    '<footer><a href="#contents">Back to the table of contents</a></footer></main></div>',
    '<script src="mermaid.min.js"></script>',
    '<script>mermaid.initialize({startOnLoad:false,securityLevel:"strict",theme:"neutral"});',
    'mermaid.run({querySelector:".mermaid",suppressErrors:true}).finally(()=>{document.documentElement.dataset.diagrams="ready"});</script>',
    '</body></html>',
].join("\n");

const unlisted = [...chapters].filter(file => !record.sections.some(section => section.id === chapterId(file)));
if (unlisted.length) throw new Error(`hoaac.json has no section for ${unlisted.join(", ")}.`);
const proven = inject(layout, record);
if (proven.warnings.length) throw new Error(proven.warnings.join("\n"));

const mermaid = path.dirname(require.resolve("mermaid/package.json"));
fs.mkdirSync(destination, { recursive: true });
fs.cpSync(path.join(book, "images"), path.join(destination, "images"), { recursive: true });
fs.copyFileSync(path.join(mermaid, "dist", "mermaid.min.js"), path.join(destination, "mermaid.min.js"));
fs.copyFileSync(path.join(mermaid, "LICENSE"), path.join(destination, "mermaid-LICENSE.txt"));
fs.writeFileSync(path.join(destination, "index.html"), proven.html);
console.log(path.join(destination, "index.html"));
