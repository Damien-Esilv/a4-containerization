(() => {
  const PARIS_CENTER = [48.8566, 2.3522];

  const state = {
    monuments: [],
    monumentMode: "loop",
    startCoord: { lat: 48.8530, lng: 2.3499, label: "Cathédrale Notre-Dame" },
    endCoord: { lat: 48.8584, lng: 2.2945, label: "Tour Eiffel" },
    pickingTarget: null, // 'start' | 'end' | null
    shapeType: "heart",
    shapeCenter: { lat: 48.8606, lng: 2.3376 },
    shapeScaleKm: 2.5,
    shapeRotationDeg: 0,
    currentRoute: null,
  };

  // --- Map setup ---
  const map = L.map("map", { zoomControl: true }).setView(PARIS_CENTER, 13);
  L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
    attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors',
    maxZoom: 19,
  }).addTo(map);

  const monumentLayer = L.layerGroup().addTo(map);
  const routeLayer = L.layerGroup().addTo(map);
  const shapePreviewLayer = L.layerGroup().addTo(map);
  let shapeCenterMarker = null;

  // --- DOM refs ---
  const tabs = document.querySelectorAll(".tab");
  const tabPanels = document.querySelectorAll(".tab-panel");
  const modeBtns = document.querySelectorAll("#monument-mode-toggle .seg-btn");
  const startSelect = document.getElementById("start-select");
  const endSelect = document.getElementById("end-select");
  const endField = document.getElementById("end-field");
  const startHint = document.getElementById("start-coord-hint");
  const endHint = document.getElementById("end-coord-hint");
  const pickStartBtn = document.getElementById("pick-start-btn");
  const pickEndBtn = document.getElementById("pick-end-btn");
  const distanceSlider = document.getElementById("distance-slider");
  const distanceValue = document.getElementById("distance-value");
  const paceSelect = document.getElementById("pace-select");
  const generateMonumentsBtn = document.getElementById("generate-monuments-btn");

  const shapeBtns = document.querySelectorAll(".shape-btn");
  const shapeScaleSlider = document.getElementById("shape-scale-slider");
  const shapeScaleValue = document.getElementById("shape-scale-value");
  const shapeRotationSlider = document.getElementById("shape-rotation-slider");
  const shapeRotationValue = document.getElementById("shape-rotation-value");
  const generateShapeBtn = document.getElementById("generate-shape-btn");

  const historyList = document.getElementById("history-list");
  const refreshHistoryBtn = document.getElementById("refresh-history-btn");

  const alertBox = document.getElementById("alert-box");
  const resultCard = document.getElementById("result-card");
  const resDistance = document.getElementById("res-distance");
  const resDuration = document.getElementById("res-duration");
  const resMonumentCount = document.getElementById("res-monument-count");
  const resMonuments = document.getElementById("res-monuments");
  const routeNameInput = document.getElementById("route-name-input");
  const saveRouteBtn = document.getElementById("save-route-btn");
  const exportGmaps = document.getElementById("export-gmaps");
  const exportAmaps = document.getElementById("export-amaps");
  const exportGpx = document.getElementById("export-gpx");
  const mapHint = document.getElementById("map-hint");

  // --- Helpers ---
  function showAlert(msg) {
    alertBox.textContent = msg;
    alertBox.classList.remove("hidden");
  }

  function clearAlert() {
    alertBox.classList.add("hidden");
    alertBox.textContent = "";
  }

  function formatDuration(minutes) {
    const total = Math.round(minutes);
    const h = Math.floor(total / 60);
    const m = total % 60;
    return h > 0 ? `${h}h${String(m).padStart(2, "0")}` : `${m} min`;
  }

  function updateCoordHints() {
    startHint.textContent = `${state.startCoord.label} (${state.startCoord.lat.toFixed(4)}, ${state.startCoord.lng.toFixed(4)})`;
    endHint.textContent = `${state.endCoord.label} (${state.endCoord.lat.toFixed(4)}, ${state.endCoord.lng.toFixed(4)})`;
  }

  function setPickMode(target) {
    state.pickingTarget = state.pickingTarget === target ? null : target;
    pickStartBtn.classList.toggle("active", state.pickingTarget === "start");
    pickEndBtn.classList.toggle("active", state.pickingTarget === "end");
    if (state.pickingTarget) {
      mapHint.textContent =
        state.pickingTarget === "start"
          ? "Cliquez sur la carte pour placer le départ"
          : "Cliquez sur la carte pour placer l'arrivée";
      mapHint.classList.remove("hidden");
    } else {
      mapHint.classList.add("hidden");
    }
  }

  // --- Shape preview math (mirrors backend) ---
  function rawShapeVertices(shapeType) {
    if (shapeType === "circle") {
      return Array.from({ length: 24 }, (_, i) => {
        const a = (2 * Math.PI * i) / 24;
        return [Math.cos(a), Math.sin(a)];
      });
    }
    if (shapeType === "triangle") {
      return [[0, 1], [0.866, -0.5], [-0.866, -0.5]];
    }
    if (shapeType === "star") {
      return Array.from({ length: 10 }, (_, i) => {
        const a = Math.PI / 2 + i * (Math.PI / 5);
        const r = i % 2 === 0 ? 1.0 : 0.42;
        return [r * Math.cos(a), r * Math.sin(a)];
      });
    }
    if (shapeType === "heart") {
      return Array.from({ length: 24 }, (_, i) => {
        const t = (2 * Math.PI * i) / 24;
        const x = 16 * Math.sin(t) ** 3;
        const y = 13 * Math.cos(t) - 5 * Math.cos(2 * t) - 2 * Math.cos(3 * t) - Math.cos(4 * t);
        return [x / 16, (y + 2.5) / 15];
      });
    }
    if (shapeType === "eiffel") {
      return [
        [0.0, 1.0], [0.07, 0.55], [0.14, 0.12], [0.32, -0.35],
        [0.68, -0.92], [0.32, -0.92], [0.18, -0.55], [-0.18, -0.55],
        [-0.32, -0.92], [-0.68, -0.92], [-0.32, -0.35], [-0.14, 0.12], [-0.07, 0.55],
      ];
    }
    if (shapeType === "crown") {
      return [
        [-0.85, -0.65], [-0.95, 0.45], [-0.45, -0.05],
        [0.0, 0.78], [0.45, -0.05], [0.95, 0.45], [0.85, -0.65],
      ];
    }
    if (shapeType === "infinity") {
      return Array.from({ length: 24 }, (_, i) => {
        const t = (2 * Math.PI * i) / 24;
        const denom = 1 + Math.sin(t) ** 2;
        return [Math.cos(t) / denom, ((Math.sin(t) * Math.cos(t)) / denom) * 1.45];
      });
    }
    if (shapeType === "diamond") {
      return [[0.0, 1.0], [0.75, 0.0], [0.0, -1.0], [-0.75, 0.0]];
    }
    if (shapeType === "butterfly") {
      return Array.from({ length: 26 }, (_, i) => {
        const t = (2 * Math.PI * i) / 26;
        const r = Math.exp(Math.cos(t)) - 2 * Math.cos(4 * t) - Math.sin(t / 12) ** 5;
        return [(r * Math.sin(t)) / 3.4, (r * Math.cos(t)) / 3.4];
      });
    }
    return [[0.18, 1.0], [-0.48, 0.08], [0.04, 0.08], [-0.22, -1.0], [0.48, -0.05], [-0.04, -0.05]];
  }

  function computeShapeLatLngs() {
    const { lat: cLat, lng: cLng } = state.shapeCenter;
    const radiusKm = state.shapeScaleKm / 2;
    const theta = (-state.shapeRotationDeg * Math.PI) / 180;
    const cosT = Math.cos(theta);
    const sinT = Math.sin(theta);
    const cosLat = Math.cos((cLat * Math.PI) / 180);

    const pts = rawShapeVertices(state.shapeType).map(([x, y]) => {
      const rx = (x * cosT - y * sinT) * radiusKm;
      const ry = (x * sinT + y * cosT) * radiusKm;
      return [cLat + ry / 111.32, cLng + rx / (111.32 * cosLat)];
    });
    pts.push(pts[0]);
    return pts;
  }

  let shapePreviewPolygon = null;

  function renderShapePreview() {
    shapePreviewLayer.clearLayers();
    shapePreviewPolygon = null;
    shapeCenterMarker = null;

    const activeTab = document.querySelector(".tab.active")?.dataset.tab;
    if (activeTab !== "shape") return;

    const pts = computeShapeLatLngs();
    shapePreviewPolygon = L.polygon(pts, {
      color: "#fb923c",
      weight: 2.5,
      dashArray: "6 6",
      fillOpacity: 0.08,
      interactive: false,
    }).addTo(shapePreviewLayer);

    const dragIcon = L.divIcon({
      className: "shape-drag-handle",
      iconSize: [22, 22],
      iconAnchor: [11, 11],
    });

    shapeCenterMarker = L.marker([state.shapeCenter.lat, state.shapeCenter.lng], {
      draggable: true,
      icon: dragIcon,
      zIndexOffset: 1000,
    })
      .addTo(shapePreviewLayer)
      .bindTooltip("Glisser pour déplacer la forme", { direction: "top", offset: [0, -10] });

    shapeCenterMarker.on("drag", (e) => {
      const pos = e.target.getLatLng();
      state.shapeCenter = { lat: pos.lat, lng: pos.lng };
      if (shapePreviewPolygon) {
        shapePreviewPolygon.setLatLngs(computeShapeLatLngs());
      }
    });
    shapeCenterMarker.on("dragend", (e) => {
      const pos = e.target.getLatLng();
      state.shapeCenter = { lat: pos.lat, lng: pos.lng };
      if (shapePreviewPolygon) {
        shapePreviewPolygon.setLatLngs(computeShapeLatLngs());
      }
    });
  }

  // --- Route rendering ---
  function displayRoute(route) {
    state.currentRoute = route;
    routeLayer.clearLayers();

    const coords = route.geometry.coordinates.map(([lng, lat]) => [lat, lng]);
    L.polyline(coords, { color: "#c2410c", weight: 8, opacity: 0.30 }).addTo(routeLayer);
    const line = L.polyline(coords, { color: "#f97316", weight: 4.5, opacity: 0.95 }).addTo(routeLayer);

    if (coords.length >= 2) {
      L.circleMarker(coords[0], {
        radius: 8,
        color: "#ffffff",
        weight: 2,
        fillColor: "#22c55e",
        fillOpacity: 1,
      })
        .bindPopup("Départ")
        .addTo(routeLayer);

      if (route.mode === "point_to_point") {
        L.circleMarker(coords[coords.length - 1], {
          radius: 8,
          color: "#ffffff",
          weight: 2,
          fillColor: "#ef4444",
          fillOpacity: 1,
        })
          .bindPopup("Arrivée")
          .addTo(routeLayer);
      }
    }

    (route.monuments || []).forEach((m) => {
      L.circleMarker([m.lat, m.lng], {
        radius: 6,
        color: "#111111",
        weight: 2,
        fillColor: "#f97316",
        fillOpacity: 1,
      })
        .bindPopup(`<strong>${m.name}</strong>`)
        .addTo(routeLayer);
    });

    map.fitBounds(line.getBounds(), { padding: [36, 36] });

    // Fill result card
    resDistance.textContent = `${route.actual_distance_km} km`;
    resDuration.textContent = formatDuration(route.duration_min);
    resMonumentCount.textContent = String((route.monuments || []).length);

    resMonuments.innerHTML = "";
    (route.monuments || []).forEach((m) => {
      const chip = document.createElement("span");
      chip.className = "chip";
      chip.textContent = m.name;
      resMonuments.appendChild(chip);
    });

    const defaultTitle =
      route.name ||
      (route.mode === "shape"
        ? `GPS Art ${route.shape_type} (${route.actual_distance_km} km)`
        : `Paris ${route.actual_distance_km} km`);
    routeNameInput.value = defaultTitle;

    const exports = route.exports || {};
    exportGmaps.href = exports.google_maps_url || "#";
    exportAmaps.href = exports.apple_maps_url || "#";

    resultCard.classList.remove("hidden");
  }

  function downloadGpx() {
    if (!state.currentRoute) return;
    const title = (routeNameInput.value || "ParisRun").replace(/[<>&"']/g, "");
    const trkpts = state.currentRoute.geometry.coordinates
      .map(([lng, lat]) => `      <trkpt lat="${lat.toFixed(6)}" lon="${lng.toFixed(6)}"></trkpt>`)
      .join("\n");
    const gpx = `<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="ParisRun" xmlns="http://www.topografix.com/GPX/1/1">
  <trk>
    <name>${title}</name>
    <trkseg>
${trkpts}
    </trkseg>
  </trk>
</gpx>`;

    const blob = new Blob([gpx], { type: "application/gpx+xml" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `${title.toLowerCase().replace(/[^a-z0-9]+/g, "-") || "parisrun"}.gpx`;
    a.click();
    URL.revokeObjectURL(url);
  }

  // --- API Calls ---
  async function loadMonuments() {
    const res = await fetch("/api/monuments");
    const data = await res.json();
    state.monuments = data.monuments || [];

    startSelect.innerHTML = "";
    endSelect.innerHTML = "";
    monumentLayer.clearLayers();

    state.monuments.forEach((m) => {
      const opt1 = new Option(`${m.name}`, m.id);
      const opt2 = new Option(`${m.name}`, m.id);
      startSelect.add(opt1);
      endSelect.add(opt2);

      const marker = L.circleMarker([m.lat, m.lng], {
        radius: 4.5,
        color: "#78716c",
        weight: 1.5,
        fillColor: "#f5f5f4",
        fillOpacity: 0.85,
      }).addTo(monumentLayer);

      marker.bindPopup(
        `<strong>${m.name}</strong><br/><small>${m.description}</small><br/>
         <button onclick="window.__setMonumentStart('${m.id}')">Départ ici</button>
         <button onclick="window.__setMonumentEnd('${m.id}')">Arrivée ici</button>`
      );
    });

    startSelect.value = "notre-dame";
    endSelect.value = "tour-eiffel";
    updateCoordHints();
  }

  window.__setMonumentStart = (id) => {
    const m = state.monuments.find((x) => x.id === id);
    if (!m) return;
    startSelect.value = id;
    state.startCoord = { lat: m.lat, lng: m.lng, label: m.name };
    updateCoordHints();
    map.closePopup();
  };

  window.__setMonumentEnd = (id) => {
    const m = state.monuments.find((x) => x.id === id);
    if (!m) return;
    endSelect.value = id;
    state.endCoord = { lat: m.lat, lng: m.lng, label: m.name };
    updateCoordHints();
    map.closePopup();
  };

  async function generateMonumentRoute() {
    clearAlert();
    generateMonumentsBtn.disabled = true;
    generateMonumentsBtn.textContent = "Calcul du tracé sur Paris…";
    try {
      const payload = {
        mode: state.monumentMode,
        start: { lat: state.startCoord.lat, lng: state.startCoord.lng },
        target_distance_km: Number(distanceSlider.value),
        pace_min_per_km: Number(paceSelect.value),
      };
      if (state.monumentMode === "point_to_point") {
        payload.end = { lat: state.endCoord.lat, lng: state.endCoord.lng };
      }

      const res = await fetch("/api/routes/generate", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      });
      const data = await res.json();
      if (!res.ok) throw new Error(data.message || data.error || "Erreur de génération");
      displayRoute(data);
    } catch (err) {
      showAlert(err.message);
    } finally {
      generateMonumentsBtn.disabled = false;
      generateMonumentsBtn.textContent = "Générer le tracé monuments";
    }
  }

  async function generateShapeRoute() {
    clearAlert();
    generateShapeBtn.disabled = true;
    generateShapeBtn.textContent = "Calage sur les rues de Paris…";
    try {
      const payload = {
        mode: "shape",
        shape_type: state.shapeType,
        center: state.shapeCenter,
        scale_km: state.shapeScaleKm,
        rotation_deg: state.shapeRotationDeg,
        pace_min_per_km: Number(paceSelect.value),
      };
      const res = await fetch("/api/routes/generate", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      });
      const data = await res.json();
      if (!res.ok) throw new Error(data.message || data.error || "Erreur de génération");
      displayRoute(data);
    } catch (err) {
      showAlert(err.message);
    } finally {
      generateShapeBtn.disabled = false;
      generateShapeBtn.textContent = "Caler la forme sur les rues";
    }
  }

  async function saveCurrentRoute() {
    if (!state.currentRoute) return;
    clearAlert();
    saveRouteBtn.disabled = true;
    try {
      const payload = {
        name: routeNameInput.value.trim() || "Parcours ParisRun",
        mode: state.currentRoute.mode,
        shape_type: state.currentRoute.shape_type,
        target_distance_km: state.currentRoute.target_distance_km,
        actual_distance_km: state.currentRoute.actual_distance_km,
        duration_min: state.currentRoute.duration_min,
        monuments: state.currentRoute.monuments || [],
        waypoints: state.currentRoute.waypoints || [],
        geometry: state.currentRoute.geometry,
      };
      const res = await fetch("/api/routes", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      });
      const saved = await res.json();
      if (!res.ok) throw new Error(saved.message || saved.error || "Erreur sauvegarde");
      saveRouteBtn.textContent = "Enregistré ✓";
      setTimeout(() => {
        saveRouteBtn.textContent = "Sauvegarder";
      }, 1800);
      loadHistory();
    } catch (err) {
      showAlert(err.message);
    } finally {
      saveRouteBtn.disabled = false;
    }
  }

  async function loadHistory() {
    try {
      const res = await fetch("/api/routes");
      const data = await res.json();
      const routes = data.routes || [];
      if (!routes.length) {
        historyList.innerHTML = '<p class="empty-state">Aucun trajet enregistré en base pour le moment.</p>';
        return;
      }
      historyList.innerHTML = "";
      routes.forEach((r) => {
        const card = document.createElement("div");
        card.className = "history-item";
        const modeLabel =
          r.mode === "shape" ? `Forme (${r.shape_type})` : r.mode === "loop" ? "Boucle" : "A → B";
        const dateStr = new Date(r.created_at).toLocaleDateString("fr-FR", {
          day: "2-digit",
          month: "short",
          hour: "2-digit",
          minute: "2-digit",
        });

        card.innerHTML = `
          <div class="history-top">
            <strong>${r.name}</strong>
            <span class="badge">${modeLabel}</span>
          </div>
          <div class="history-meta">
            ${r.actual_distance_km} km · ${formatDuration(r.duration_min)} · ${(r.monuments || []).length} monuments · ${dateStr}
          </div>
          <div class="history-actions">
            <button type="button" class="load-btn">Afficher sur carte</button>
            <button type="button" class="del-btn">Supprimer</button>
          </div>
        `;

        card.querySelector(".load-btn").addEventListener("click", async () => {
          const detailRes = await fetch(`/api/routes/${r.id}`);
          if (detailRes.ok) {
            const fullRoute = await detailRes.json();
            displayRoute(fullRoute);
          }
        });

        card.querySelector(".del-btn").addEventListener("click", async () => {
          const delRes = await fetch(`/api/routes/${r.id}`, { method: "DELETE" });
          if (delRes.ok) loadHistory();
        });

        historyList.appendChild(card);
      });
    } catch {
      historyList.innerHTML = '<p class="empty-state">Impossible de charger PostgreSQL.</p>';
    }
  }

  async function loadInfraStatus() {
    const hPill = document.getElementById("status-health");
    const rPill = document.getElementById("status-ready");
    const vPill = document.getElementById("status-version");
    try {
      const [h, r, v] = await Promise.all([
        fetch("/healthz"),
        fetch("/readyz"),
        fetch("/version"),
      ]);
      hPill.textContent = h.ok ? "API: OK" : "API: KO";
      hPill.classList.toggle("bad", !h.ok);
      rPill.textContent = r.ok ? "PostgreSQL: Ready" : "PostgreSQL: Down";
      rPill.classList.toggle("bad", !r.ok);
      if (v.ok) {
        const vj = await v.json();
        vPill.textContent = `${vj.version} (${vj.git_sha.slice(0, 7)})`;
      }
    } catch {
      hPill.textContent = "API: Offline";
      hPill.classList.add("bad");
    }
  }

  // --- Event wiring ---
  tabs.forEach((btn) => {
    btn.addEventListener("click", () => {
      tabs.forEach((t) => t.classList.remove("active"));
      tabPanels.forEach((p) => p.classList.remove("active"));
      btn.classList.add("active");
      document.getElementById(`tab-${btn.dataset.tab}`).classList.add("active");
      setPickMode(null);
      renderShapePreview();
      if (btn.dataset.tab === "history") loadHistory();
    });
  });

  modeBtns.forEach((btn) => {
    btn.addEventListener("click", () => {
      modeBtns.forEach((b) => b.classList.remove("active"));
      btn.classList.add("active");
      state.monumentMode = btn.dataset.mode;
      endField.classList.toggle("hidden", state.monumentMode !== "point_to_point");
    });
  });

  startSelect.addEventListener("change", () => {
    const m = state.monuments.find((x) => x.id === startSelect.value);
    if (m) {
      state.startCoord = { lat: m.lat, lng: m.lng, label: m.name };
      updateCoordHints();
    }
  });

  endSelect.addEventListener("change", () => {
    const m = state.monuments.find((x) => x.id === endSelect.value);
    if (m) {
      state.endCoord = { lat: m.lat, lng: m.lng, label: m.name };
      updateCoordHints();
    }
  });

  pickStartBtn.addEventListener("click", () => setPickMode("start"));
  pickEndBtn.addEventListener("click", () => setPickMode("end"));

  distanceSlider.addEventListener("input", () => {
    distanceValue.textContent = `${distanceSlider.value} km`;
  });

  shapeBtns.forEach((btn) => {
    btn.addEventListener("click", () => {
      shapeBtns.forEach((b) => b.classList.remove("active"));
      btn.classList.add("active");
      state.shapeType = btn.dataset.shape;
      renderShapePreview();
    });
  });

  shapeScaleSlider.addEventListener("input", () => {
    state.shapeScaleKm = Number(shapeScaleSlider.value);
    shapeScaleValue.textContent = `${state.shapeScaleKm} km`;
    renderShapePreview();
  });

  shapeRotationSlider.addEventListener("input", () => {
    state.shapeRotationDeg = Number(shapeRotationSlider.value);
    shapeRotationValue.textContent = `${state.shapeRotationDeg}°`;
    renderShapePreview();
  });

  map.on("click", (e) => {
    const activeTab = document.querySelector(".tab.active")?.dataset.tab;
    if (state.pickingTarget === "start") {
      state.startCoord = { lat: e.latlng.lat, lng: e.latlng.lng, label: "Point carte" };
      updateCoordHints();
      setPickMode(null);
    } else if (state.pickingTarget === "end") {
      state.endCoord = { lat: e.latlng.lat, lng: e.latlng.lng, label: "Point carte" };
      updateCoordHints();
      setPickMode(null);
    } else if (activeTab === "shape") {
      state.shapeCenter = { lat: e.latlng.lat, lng: e.latlng.lng };
      renderShapePreview();
    }
  });

  generateMonumentsBtn.addEventListener("click", generateMonumentRoute);
  generateShapeBtn.addEventListener("click", generateShapeRoute);
  saveRouteBtn.addEventListener("click", saveCurrentRoute);
  refreshHistoryBtn.addEventListener("click", loadHistory);
  exportGpx.addEventListener("click", downloadGpx);

  // --- Init ---
  loadMonuments();
  loadHistory();
  loadInfraStatus();
})();
