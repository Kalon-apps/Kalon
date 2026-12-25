// Written by Kalon. Spotify shows new colours at once, without a restart: this reads its colour file again and wears what is new.
(() => {
  let worn;
  const look = async () => {
    if (document.hidden) return;
    try {
      const colours = await (await fetch("/colors.css", { cache: "no-store" })).text();
      // Read while it is being written, it has no end yet.
      if (colours === worn || !colours.includes("--spice-main:") || !colours.trimEnd().endsWith("}")) return;
      worn = colours;
      // Set one by one, since a page may silently refuse a whole style sheet that is added later.
      for (const [, name, value] of colours.matchAll(/(--spice-[\w-]+):\s*([^;]+);/g)) document.documentElement.style.setProperty(name, value);
    } catch {}
  };
  document.addEventListener("visibilitychange", look);
  setInterval(look, 2000);
  look();
})();
