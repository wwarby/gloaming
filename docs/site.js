// Language menu: remember the choice, so automatic detection never overrides it.
document.querySelectorAll("[data-lang-menu]").forEach((menu) => {
  menu.addEventListener("change", () => {
    try { localStorage.setItem("lang", menu.selectedOptions[0].dataset.code); } catch { /* private mode */ }
    location.href = menu.value;
  });
});

// Scatter twinkling stars across the hero sky, thicker towards the top.
const sky = document.getElementById("stars");
if (sky) {
  const count = Math.min(220, Math.round((innerWidth * innerHeight) / 8000));
  for (let i = 0; i < count; i++) {
    const star = document.createElement("i");
    const y = Math.pow(Math.random(), 1.8) * 75;
    star.className = Math.random() < 0.12 ? "star big" : "star";
    star.style.cssText = `left:${Math.random() * 100}%;top:${y}%;--d:${3 + Math.random() * 6}s;--delay:-${Math.random() * 8}s;--o:${0.3 + Math.random() * 0.7 * (1 - y / 85)}`;
    sky.append(star);
  }
}
