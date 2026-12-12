// ==UserScript==
// @name         5eTools Homebrew Mirror (grimoire)
// @namespace    grimoire
// @version      1.0.0
// @description  Mirror editable homebrew docs to the 5etools-save sidecar on moon on every editor save. Fire-and-forget: editor works fine if the sidecar is down.
// @match        https://5e.tools/*
// @match        https://5etools.moon.thatpine.dev/*
// @match        http://localhost:8080/*
// @match        http://127.0.0.1:8080/*
// @match        http://moon:8080/*
// @match        http://moon.tail7eaffc.ts.net:*/*
// @run-at       document-idle
// @grant        none
// ==/UserScript==

(function () {
	"use strict";
	const SIDECAR = "https://5etools.moon.thatpine.dev/save-brew"; // moon, over the tailnet

	function mirror (brews) {
		try {
			const docs = (brews || [])
				.filter(b => b && b.head && b.head.isEditable && b.body)
				.map(b => ({head: {docIdLocal: b.head.docIdLocal, filename: b.head.filename || null}, body: b.body}));
			fetch(SIDECAR, {
				method: "POST",
				headers: {"Content-Type": "application/json"},
				body: JSON.stringify({docs}),
			}).catch(() => { /* sidecar down: editor is unaffected */ });
		} catch (e) { /* never break the editor */ }
	}

	function hook (tries) {
		const BrewUtil2 = globalThis.BrewUtil2;
		if (!BrewUtil2 || typeof BrewUtil2.pSetBrew !== "function") {
			if ((tries || 0) < 120) setTimeout(() => hook((tries || 0) + 1), 500);
			return;
		}
		if (BrewUtil2.__grimoire_hooked) return;
		BrewUtil2.__grimoire_hooked = true;
		const orig = BrewUtil2.pSetBrew.bind(BrewUtil2);
		BrewUtil2.pSetBrew = async function (val, opts) {
			const out = await orig(val, opts);
			mirror(val);
			return out;
		};
	}

	hook(0);
})();
