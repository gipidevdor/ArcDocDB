/* Progressive enhancement. Reading and navigation work without JavaScript. */
(() => {
  "use strict";
  const root = document.documentElement;
  const base = new URL(document.body.dataset.root || "./", document.baseURI);
  const modified = event => event.ctrlKey || event.metaKey || event.altKey || event.shiftKey;
  const themeButton = document.querySelector(".theme-toggle");
  const systemDark = matchMedia("(prefers-color-scheme: dark)");
  const darkSources = document.querySelectorAll('picture source[media="(prefers-color-scheme: dark)"]');
  const themes = ["system", "light", "dark"];
  let theme = "system";
  try { theme = localStorage.getItem("arcdocdb-theme") || "system"; } catch (_) { /* Private browsing. */ }
  if (!themes.includes(theme)) theme = "system";
  const nextTheme = () => themes[(themes.indexOf(theme) + 1) % themes.length];
  function applyTheme() {
    if (theme === "system") delete root.dataset.theme;
    else root.dataset.theme = theme;
    themeButton.title = `Use ${nextTheme()} appearance (currently ${theme})`;
    themeButton.setAttribute("aria-label", themeButton.title);
    for (const source of darkSources) {
      source.media = theme === "system" ? systemDark.media : theme === "dark" ? "all" : "not all";
    }
  }
  applyTheme();
  themeButton.addEventListener("click", () => {
    theme = nextTheme();
    try {
      if (theme === "system") localStorage.removeItem("arcdocdb-theme");
      else localStorage.setItem("arcdocdb-theme", theme);
    } catch (_) { /* Optional preference. */ }
    applyTheme();
  });
  themeButton.hidden = false;

  const copyButton = document.querySelector(".copy-code");
  if (copyButton && navigator.clipboard?.writeText) {
    const example = copyButton.closest(".example");
    const status = example.querySelector(".copy-status");
    let timer;
    copyButton.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(example.querySelector("code").textContent);
        status.textContent = "Copied";
      } catch (_) {
        status.textContent = "Copy failed";
      }
      clearTimeout(timer);
      timer = setTimeout(() => { status.textContent = ""; }, 2000);
    });
    copyButton.hidden = false;
  }

  for (const menu of document.querySelectorAll(".mobile-navigation, .mobile-toc")) {
    menu.addEventListener("keydown", event => {
      if (event.key !== "Escape" || !menu.open) return;
      menu.open = false;
      menu.querySelector("summary").focus();
    });
    menu.addEventListener("click", event => {
      if (!modified(event) && event.target.closest("a")) menu.open = false;
    });
  }
  const navigation = document.querySelector(".mobile-navigation");
  function dismissNavigation(event) {
    if (navigation.open && !navigation.contains(event.target)) navigation.open = false;
  }
  document.addEventListener("focusin", dismissNavigation);
  document.addEventListener("click", dismissNavigation);

  function openCollection() {
    const collection = document.querySelector(".collection:target");
    if (collection) collection.open = true;
  }
  openCollection();
  addEventListener("hashchange", openCollection);

  const dialog = document.querySelector(".search-dialog");
  const pageInput = document.querySelector(".page-search input");
  function openSearch(event) {
    if (!pageInput && !dialog.showModal) return;
    event.preventDefault();
    if (!pageInput && !dialog.open) dialog.showModal();
    const input = pageInput || dialog.querySelector("input");
    input.focus();
    input.select();
  }
  for (const link of document.querySelectorAll("[data-search-open]")) {
    if (!pageInput && dialog.showModal) link.setAttribute("aria-haspopup", "dialog");
    link.addEventListener("click", event => {
      if (!modified(event)) openSearch(event);
    });
  }
  document.querySelector("[data-search-close]").addEventListener("click", () => dialog.close());
  dialog.addEventListener("click", event => {
    // A symbol can link to another section of the same page.
    if (!modified(event) && event.target.closest("a")) dialog.close();
    if (event.target !== dialog) return;
    const bounds = dialog.getBoundingClientRect();
    if (event.clientX < bounds.left || event.clientX > bounds.right || event.clientY < bounds.top || event.clientY > bounds.bottom) dialog.close();
  });
  document.addEventListener("keydown", event => {
    if (event.defaultPrevented || event.isComposing || event.altKey || event.shiftKey) return;
    if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") openSearch(event);
  });
  // Keep punctuation such as … intact so matches line up with the source text.
  const normalize = value => value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
  let indexPromise;
  function loadIndex() {
    if (!indexPromise) {
      indexPromise = fetch(new URL("search-index.json", base), {credentials: "omit", referrerPolicy: "no-referrer"}).then(response => {
        if (!response.ok) throw new Error("Index unavailable");
        return response.json();
      }).then(pages => pages.map(page => ({...page, name: normalize(page.title), body: normalize(page.text), pathKey: normalize(page.path)})))
        .catch(error => { indexPromise = undefined; throw error; });
    }
    return indexPromise;
  }
  function highlighted(text, terms) {
    const fragment = document.createDocumentFragment();
    // Highlight literal terms only; no user input is interpreted as HTML or regex.
    const lowered = normalize(text);
    let position = 0;
    while (position < text.length) {
      let best = text.length, length = 0;
      for (const term of terms) {
        const found = lowered.indexOf(term, position);
        if (found >= 0 && found < best) { best = found; length = term.length; }
      }
      fragment.append(document.createTextNode(text.slice(position, best)));
      if (!length) break;
      const mark = document.createElement("mark");
      mark.textContent = text.slice(best, best + length);
      fragment.append(mark);
      position = best + length;
    }
    return fragment;
  }
  for (const form of document.querySelectorAll(".search-form")) {
    const container = form.closest("dialog") || form.closest("article");
    const input = form.querySelector("input");
    const status = container.querySelector(".search-status");
    const hint = status.textContent;
    const results = container.querySelector(".search-results");
    let timer, generation = 0;
    const search = async () => {
      const current = ++generation;
      const query = normalize(input.value.trim().slice(0, 160));
      const terms = query.split(/\s+/).filter(Boolean).slice(0, 8);
      results.replaceChildren();
      if (!terms.length) { status.textContent = hint; return; }
      status.textContent = "Searching…";
      try {
        const pages = await loadIndex();
        if (current !== generation) return;
        const matches = pages.map(page => {
          let score = 0;
          for (const term of terms) {
            const inName = page.name.includes(term), inPath = page.pathKey.includes(term), inBody = page.body.includes(term);
            if (!inName && !inPath && !inBody) return null;
            score += (inName ? 20 : 0) + (inPath ? 8 : 0) + (inBody ? 1 : 0);
          }
          return {page, score: score + (page.name === query ? 100 : 0)};
        }).filter(Boolean).sort((a, b) => b.score - a.score || a.page.path.localeCompare(b.page.path));
        status.textContent = matches.length ? `${matches.length} ${matches.length === 1 ? "result" : "results"}${matches.length > 30 ? ". Showing the first 30" : ""}.` : "No results. Try fewer words or an API identifier.";
        for (const {page} of matches.slice(0, 30)) {
          const item = document.createElement("li"), link = document.createElement("a");
          link.href = new URL(page.url, base).href;
          const group = document.createElement("span"); group.className = "search-result-group"; group.textContent = page.group;
          const title = document.createElement("h3"); title.append(highlighted(page.title, terms));
          const first = terms.find(term => page.body.includes(term));
          const position = first ? Math.max(0, page.body.indexOf(first) - 65) : 0;
          const excerpt = (position ? "…" : "") + page.text.slice(position, position + 200)
            + (page.text.length > position + 200 ? "…" : "");
          const snippet = document.createElement("p"); snippet.append(highlighted(excerpt, terms));
          link.append(group, title, snippet); item.append(link); results.append(item);
        }
      } catch (_) {
        if (current !== generation) return;
        const link = document.createElement("a");
        link.href = new URL("library.html", base).href;
        link.textContent = "Browse all documents";
        status.replaceChildren("Search is unavailable. ", link);
      }
    };
    container.addEventListener("keydown", event => {
      if (event.isComposing || modified(event) || (event.key !== "ArrowDown" && event.key !== "ArrowUp")) return;
      if (event.target !== input && !results.contains(event.target)) return;
      const options = [input, ...results.querySelectorAll("a")];
      const next = options[options.indexOf(event.target) + (event.key === "ArrowDown" ? 1 : -1)];
      if (!next) return;
      event.preventDefault();
      next.focus();
    });
    form.addEventListener("submit", event => { event.preventDefault(); clearTimeout(timer); search(); });
    input.addEventListener("input", () => {
      clearTimeout(timer);
      ++generation;
      results.replaceChildren();
      timer = setTimeout(search, 160);
    });
    // Enable only after submit is intercepted. No-JS and script-failure paths
    // must never fall back to sending a query through a hosting request.
    form.querySelectorAll("input, button").forEach(control => { control.disabled = false; });
    input.value = "";
  }

  // Keep diagrams optional: source remains readable even if rendering fails.
  const diagrams = Array.from(document.querySelectorAll("pre.mermaid"), block => ({block}));
  if (diagrams.length) {
    let generation = 0, lastScheme;
    const render = async () => {
      const {mermaid} = globalThis;
      const style = getComputedStyle(root);
      if (!mermaid || lastScheme === style.colorScheme) return;
      lastScheme = style.colorScheme;
      const current = ++generation;
      const color = name => style.getPropertyValue(`--${name}`).trim();
      mermaid.initialize({
        startOnLoad: false, securityLevel: "strict", theme: "base", fontFamily: style.fontFamily,
        themeVariables: {
          darkMode: lastScheme === "dark", background: color("paper"), textColor: color("ink"),
          primaryColor: color("wash"), primaryTextColor: color("ink"), primaryBorderColor: color("quiet"),
          lineColor: color("quiet"), secondaryColor: color("wash"), tertiaryColor: color("paper")
        }
      });
      for (const [n, diagram] of diagrams.entries()) {
        const {block} = diagram;
        try {
          const {svg} = await mermaid.render(`arc-diagram-${current}-${n}`, block.textContent);
          if (current !== generation) return;
          const figure = diagram.figure || document.createElement("figure");
          // Mermaid's strict renderer sanitizes its own SVG; raw Markdown source
          // and search input never enter this HTML sink.
          figure.innerHTML = svg;
          const description = block.dataset.diagramDescription;
          const graphic = figure.querySelector("svg");
          if (graphic && description) {
            graphic.setAttribute("role", "img");
            graphic.setAttribute("aria-label", description);
          }
          if (diagram.figure) continue;
          diagram.figure = figure;
          figure.className = "diagram";
          const details = document.createElement("details"); details.className = "diagram-source";
          const summary = document.createElement("summary"); summary.textContent = "Diagram source";
          block.replaceWith(figure, details); details.append(summary, block);
        } catch (_) { /* Preserve original diagram source. */ }
      }
    };
    if (document.readyState === "complete") render(); else addEventListener("load", render, {once: true});
    themeButton.addEventListener("click", render);
    systemDark.addEventListener("change", render);
  }

  const sections = Array.from(document.querySelectorAll(".page-toc nav a[href^='#']"), link => ({
    link, heading: document.getElementById(decodeURIComponent(link.hash.slice(1)))
  })).filter(section => section.heading);
  if (sections.length) {
    let active;
    const updateSection = () => {
      // Follow the same offsets as fragment navigation, including API sections.
      const offset = (parseFloat(getComputedStyle(root).scrollPaddingTop) || 0)
        + (parseFloat(getComputedStyle(sections[0].heading).scrollMarginTop) || 0) + 1;
      let low = 0, high = sections.length;
      while (low < high) {
        const mid = Math.floor((low + high) / 2);
        if (sections[mid].heading.getBoundingClientRect().top <= offset) low = mid + 1;
        else high = mid;
      }
      const atEnd = scrollY > 0 && scrollY + innerHeight >= root.scrollHeight - 1;
      const link = sections[(atEnd ? sections.length : low) - 1]?.link;
      if (link === active) return;
      active?.removeAttribute("aria-current");
      active = link;
      active?.setAttribute("aria-current", "location");
    };
    addEventListener("scroll", updateSection, {passive: true});
    addEventListener("resize", updateSection);
    updateSection();
  }
})();
