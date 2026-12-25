// Written by Kalon. Spotify shows new colours at once, without a restart: this reads its colour file again and wears what is new.
(() => {
  const style = document.createElement("style");
  let worn;
  const look = async () => {
    if (document.hidden) return;
    try {
      const answer = await fetch("/colors.css", { cache: "no-store" });
      const colours = answer.ok ? await answer.text() : "";
      // Read while it is being written, it has no end yet.
      if (colours === worn || !colours.includes("--spice-main:") || !colours.trimEnd().endsWith("}")) return;
      worn = colours;
      style.textContent = colours;
      document.head.append(style);
    } catch {}
  };
  document.addEventListener("visibilitychange", look);
  setInterval(look, 2000);
  look();
})();
