"""Render all 19 Starfall Command Play Decision Tree cutscenes as 1920x1080 (16:9) MP4s."""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
import os
from pathlib import Path
import shutil
import subprocess

PROJECT = Path(__file__).resolve().parents[1]
SCENE = "res://tests/e2e/record_cutscene.gd"

CUTSCENES: list[dict[str, str]] = [
    {
        "num": "01",
        "slug": "01-opening-the-deal",
        "id": "intro_cinematic",
        "node": "story:intro_cinematic",
        "short_title": "Opening I: The Deal",
        "youtube_title": "Starfall Command Cutscene 01 — Opening I: The Deal (Blackgate Suit-Up)",
        "summary": "Convict 626 (Corporal Trychus) is welded into permanent Mk-IV penal power armor inside Blackgate Penitentiary's Sub-Level 09 Crucible by Chancellor Morrow.",
    },
    {
        "num": "02",
        "slug": "02-opening-public-enemy",
        "id": "saloon_whiskey_intro",
        "node": "story:intro_cinematic",
        "short_title": "Opening II: Public Enemy",
        "youtube_title": "Starfall Command Cutscene 02 — Opening II: Public Enemy (Vesper Outpost Saloon)",
        "summary": "Inside a dusty Vesper IV frontier saloon, Anchor Kade Vance broadcasts Captain Vale's warrant on FRN before Pilot Sable bursts in with news of Directorate highway patrols, launching Operation 01: Cut the Signal.",
    },
    {
        "num": "03",
        "slug": "03-act-1-old-times",
        "id": "arc_1_vesper",
        "node": "story:arc_1_vesper",
        "short_title": "Act I: Old Times",
        "youtube_title": "Starfall Command Cutscene 03 — Act I: Old Times (Trychus Reunion)",
        "summary": "After toppling the Vesper Gate relay, Corporal Trychus reunites with Captain Vale in the saloon and pitches an independent science foundation contract to seize the Aurelian Relic at White Ridge.",
    },
    {
        "num": "04",
        "slug": "04-act-2-escape-dawn-reach",
        "id": "arc_2_dawn",
        "node": "story:arc_2_dawn",
        "short_title": "Act II: Escape Dawn Reach",
        "youtube_title": "Starfall Command Cutscene 04 — Act II: Escape from Dawn Reach (Board MSV Starfall)",
        "summary": "As Gnarl Brood swarms overrun Dawn Reach, MSV Starfall drops out of FTL overhead to clear pursuing Needlewings, dock Sable's Rampart in Bay 07, and open the four-branch sector star map.",
    },
    {
        "num": "05",
        "slug": "05-choice-1-haven-dilemma",
        "id": "dilemma_haven",
        "node": "branch:haven",
        "short_title": "Choice I Dilemma: Fate of Haven",
        "youtube_title": "Starfall Command Cutscene 05 — Choice I Dilemma: Fate of the Haven Colonies",
        "summary": "Aurelian Concord High Executor Selene moves her Purifier warship to glass spore-infected Haven, while Dr. Lira pleads with Captain Vale to shatter the Concord shield links so she can finish an antiserum.",
    },
    {
        "num": "06",
        "slug": "06-choice-1a-haven-saved",
        "id": "outcome_haven_saved",
        "node": "branch:haven:sanctuary",
        "short_title": "Choice I-A: A Good Man (Saved)",
        "youtube_title": "Starfall Command Cutscene 06 — Choice I Outcome A: A Good Man (Haven Saved)",
        "summary": "After Meridian Kestrels bring down the Purifier's shield links in Sanctuary Skies, High Executor Selene withdraws in respect and Dr. Lira's antiserum cures the Haven settlements.",
    },
    {
        "num": "07",
        "slug": "07-choice-1b-haven-infested",
        "id": "outcome_haven_infested",
        "node": "branch:haven:purge",
        "short_title": "Choice I-B: Haven's Fall (Infested)",
        "youtube_title": "Starfall Command Cutscene 07 — Choice I Outcome B: Haven's Fall (Infested)",
        "summary": "Following the containment purge at Cinder Haven, biohazard klaxons lock down Lab 01 aboard MSV Starfall when bioscans reveal Dr. Lira was already carrying the Gnarl spore virus.",
    },
    {
        "num": "08",
        "slug": "08-prophecy-1-nerals-warning",
        "id": "neral_crystal_arrival",
        "node": "story:neral_crystal_arrival",
        "short_title": "Prophecy I: Neral's Warning",
        "youtube_title": "Starfall Command Cutscene 08 — Prophecy I: Shadow of Prophecy (Neral's Warning)",
        "summary": "Deck lights cut out aboard MSV Starfall as cloaked Concord Prelate Seer Neral delivers the Memory Crystal, revealing the apocalyptic shadow that consumes the stars if the Relic fails.",
    },
    {
        "num": "09",
        "slug": "09-choice-2-covert-dilemma",
        "id": "dilemma_covert",
        "node": "branch:covert",
        "short_title": "Choice II Dilemma: Ghost vs. Specter",
        "youtube_title": "Starfall Command Cutscene 09 — Choice II Dilemma: Ghost vs. Specter",
        "summary": "Warden Kael asks Captain Vale to storm Blackgate Prison and recruit his Aether-fueled Specters, while Shade Agent Voss warns on an encrypted link that Kael's Specters are unstable psionic killers.",
    },
    {
        "num": "10",
        "slug": "10-choice-2a-phantom-strike-voss",
        "id": "outcome_covert_voss",
        "node": "branch:covert:voss",
        "short_title": "Choice II-A: Phantom Strike (Voss)",
        "youtube_title": "Starfall Command Cutscene 10 — Choice II Outcome A: Phantom Strike (Agent Voss)",
        "summary": "After dismantling Kael's shadow facilities in Glass Knife, Warden Kael ambushes Deck 04 in a psionic rage—only for Shade Agent Voss to neutralize him and pledge the Shade Corps to the Starfall.",
    },
    {
        "num": "11",
        "slug": "11-choice-2b-blackgate-liberated-kael",
        "id": "outcome_covert_blackgate",
        "node": "branch:covert:blackgate",
        "short_title": "Choice II-B: A Better Tomorrow (Kael)",
        "youtube_title": "Starfall Command Cutscene 11 — Choice II Outcome B: A Better Tomorrow (Blackgate Liberated)",
        "summary": "After breaching Blackgate Penitentiary, FRN broadcasts dissidents, poets, and scientists walking free as Warden Kael binds his Specter brotherhood to the Meridian Guard.",
    },
    {
        "num": "12",
        "slug": "12-prophecy-2-echoes-of-eternity",
        "id": "prophecy_epilogue",
        "node": "story:prophecy_epilogue",
        "short_title": "Prophecy II: Echoes of Eternity",
        "youtube_title": "Starfall Command Cutscene 12 — Prophecy II: Echoes of Eternity",
        "summary": "Completing all four Memory Crystal operations witnesses the Concord archive's final stand in Last Light and locks Captain Vale onto assembling every shard of the Aurelian Relic before Cinderfall.",
    },
    {
        "num": "13",
        "slug": "13-rebellion-media-blitz",
        "id": "rebellion_media_blitz",
        "node": "story:rebellion_media_blitz",
        "short_title": "Rebellion: Media Blitz",
        "youtube_title": "Starfall Command Cutscene 13 — Airwave Coup: Truth on the Airwaves (Media Blitz)",
        "summary": "Captured Directorate recordings hijack FRN Studio 01 live on air, broadcasting Chancellor Morrow's secret order abandoning Dawn Reach and igniting citizen uprisings across the capital.",
    },
    {
        "num": "14",
        "slug": "14-stage-6-cantina-bar-fight",
        "id": "cantina_bar_fight",
        "node": "story:cantina_bar_fight",
        "short_title": "Stage 6: Cantina Bar Fight",
        "youtube_title": "Starfall Command Cutscene 14 — Stage 6: Cantina Bar Fight & Dangerous Game",
        "summary": "Tensions erupt in The Rust & Thruster over allying with Marshal Arden's fleet until Captain Vale short-circuits Trychus's power armor with 50,000 volts from the jukebox conduit and seals the Cinderfall invasion pact on the bridge.",
    },
    {
        "num": "15",
        "slug": "15-choice-3-cinderfall-dilemma",
        "id": "dilemma_cinderfall",
        "node": "branch:cinderfall",
        "short_title": "Choice III Dilemma: Gates of Hell",
        "youtube_title": "Starfall Command Cutscene 15 — Choice III Dilemma: Gates of Hell (Cinderfall Vector)",
        "summary": "At the volcanic Cinderfall forward trench camp, Marshal Arden and Corporal Trychus lay out the final tactical choice: flood the Brood's subterranean lava tunnels (Into the Deep) or shatter their orbital flyer platforms (Skybreaker).",
    },
    {
        "num": "16",
        "slug": "16-choice-3a-fire-in-the-belly-tunnels",
        "id": "outcome_cinderfall_tunnels",
        "node": "branch:cinderfall:tunnels",
        "short_title": "Choice III-A: Fire in the Belly",
        "youtube_title": "Starfall Command Cutscene 16 — Choice III Outcome A: Belly of the Beast (Fire in the Belly)",
        "summary": "Seismic charges detonate deep beneath Cinderfall, flooding the Brood's subterranean worm network with magma and eliminating tunnel ambushes in the campaign finale.",
    },
    {
        "num": "17",
        "slug": "17-choice-3b-shattered-skies",
        "id": "outcome_cinderfall_sky",
        "node": "branch:cinderfall:sky",
        "short_title": "Choice III-B: Shattered Skies",
        "youtube_title": "Starfall Command Cutscene 17 — Choice III Outcome B: Skybreaker (Shattered Skies)",
        "summary": "All four orbital cooling towers go critical above Cinderfall, burning the Brood's sky platforms and heavy air Leviathans out of the upper atmosphere before the finale.",
    },
    {
        "num": "18",
        "slug": "18-finale-1-fire-and-fury",
        "id": "finale_fire_and_fury",
        "node": "story:finale_fire_and_fury",
        "short_title": "Finale I: Fire and Fury",
        "youtube_title": "Starfall Command Cutscene 18 — Finale I: Fire and Fury (Cinderfall Trench Speech)",
        "summary": "Standing beside the charging five-piece Aurelian Relic at Operation 29: The Last Charge, Captain Vale and Marshal Arden rally every outlaw, colonist, and trooper for thirty minutes of fire and fury.",
    },
    {
        "num": "19",
        "slug": "19-finale-2-the-showdown",
        "id": "arc_4_victory",
        "node": "story:arc_4_victory",
        "short_title": "Finale II: The Showdown",
        "youtube_title": "Starfall Command Cutscene 19 — Finale II: The Showdown & Dawn Over Cinderfall",
        "summary": "Dr. Aster triggers the 100% Aurelian Relic nova across Cinderfall, Captain Vale and Corporal Trychus break Chancellor Morrow's Blackgate penal-seal standoff in the crater, and Sable's Ramparts descend through a golden sunrise.",
    },
]


def _run_hidden(command: list[str], log_path: Path, env: dict | None = None, timeout: int = 600) -> None:
    options: dict = {}
    if os.name == "nt":
        startup = subprocess.STARTUPINFO()
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = subprocess.SW_HIDE
        options.update(startupinfo=startup, creationflags=subprocess.CREATE_NO_WINDOW)
    with log_path.open("wb") as stream:
        proc = subprocess.Popen(command, cwd=PROJECT, env=env, stdout=stream, stderr=subprocess.STDOUT, **options)
        try:
            code = proc.wait(timeout=timeout)
        except BaseException:
            proc.kill()
            proc.wait()
            raise
    if code != 0:
        raise RuntimeError(f"Command failed ({code}); see {log_path}")


def render_one(entry: dict[str, str], out_root: Path, godot: str, ffmpeg: str, ffprobe: str, port: int) -> dict:
    slug = entry["slug"]
    work = out_root / "work" / slug
    work.mkdir(parents=True, exist_ok=True)
    mp4_dir = out_root / "mp4"
    mp4_dir.mkdir(parents=True, exist_ok=True)
    posters_dir = out_root / "posters"
    posters_dir.mkdir(parents=True, exist_ok=True)

    mp4_path = mp4_dir / f"{slug}.mp4"
    avi_path = work / "capture.avi"
    save_path = work / "campaign.cfg"
    prefs_path = work / "prefs.cfg"
    for stale in (avi_path, save_path, prefs_path, work / "report.json"):
        if stale.exists():
            stale.unlink()

    env = os.environ.copy()
    env.update(
        RTS_MODE="backend",
        RTS_WEB_SERVICE_PORT=str(port),
        RTS_CAMPAIGN_PROGRESS_PATH=str(save_path),
        RTS_DISPLAY_PREFS=str(prefs_path),
    )
    cmd = [
        godot,
        "--path", str(PROJECT),
        "--position", "-2800,-1700",
        "--resolution", "1920x1080",
        "--fixed-fps", "30",
        "--quit-after", "9000",
        "--write-movie", str(avi_path),
        "--script", SCENE,
        "--", str(work), f"--cutscene={entry['id']}", "--no-music",
    ]
    _run_hidden(cmd, work / "godot.log", env=env)

    report_file = work / "report.json"
    if not report_file.exists():
        raise RuntimeError(f"Missing report.json for {slug}; see {work / 'godot.log'}")
    report = json.loads(report_file.read_text(encoding="utf-8"))
    if not report.get("passed"):
        raise RuntimeError(f"Cutscene {slug} failed validation: {report}")

    _run_hidden(
        [
            ffmpeg, "-nostdin", "-v", "warning", "-y",
            "-i", str(avi_path),
            "-map", "0:v:0", "-map", "0:a:0",
            "-vf", "scale=1920:1080:flags=lanczos,setsar=1:1",
            "-aspect", "16:9",
            "-c:v", "libx264", "-preset", "fast", "-crf", "18",
            "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2",
            "-movflags", "+faststart",
            str(mp4_path),
        ],
        work / "ffmpeg.log",
    )
    if avi_path.exists():
        avi_path.unlink()

    poster_png = work / "poster.png"
    poster_webp = posters_dir / f"{slug}.webp"
    if poster_png.exists():
        _run_hidden(
            [
                ffmpeg, "-nostdin", "-v", "warning", "-y",
                "-i", str(poster_png),
                "-vf", "scale=960:540:flags=lanczos",
                "-quality", "86",
                str(poster_webp),
            ],
            work / "poster_webp.log",
        )

    probe = subprocess.run(
        [ffprobe, "-v", "error", "-show_streams", "-show_format", "-of", "json", str(mp4_path)],
        capture_output=True, text=True, check=True,
    )
    meta = json.loads(probe.stdout)
    streams = {s["codec_type"]: s for s in meta.get("streams", [])}
    if set(streams.keys()) != {"video", "audio"}:
        raise RuntimeError(f"{slug}: expected video+audio streams, got {list(streams.keys())}")
    v_stream = streams["video"]
    if int(v_stream["width"]) != 1920 or int(v_stream["height"]) != 1080:
        raise RuntimeError(f"{slug}: expected 1920x1080 widescreen, got {v_stream['width']}x{v_stream['height']}")

    duration = float(meta["format"]["duration"])
    print(f"[OK] {slug}.mp4 ({duration:.1f}s, 1920x1080 16:9)", flush=True)
    return {
        **entry,
        "mp4": str(mp4_path),
        "poster_webp": str(poster_webp) if poster_webp.exists() else "",
        "duration_seconds": round(duration, 2),
        "shots": report.get("shots", 1),
    }


def capture_tree_screenshots(out_root: Path, godot: str, ffmpeg: str, port: int) -> list[str]:
    work = out_root / "work" / "decision-tree-ui"
    work.mkdir(parents=True, exist_ok=True)
    posters_dir = out_root / "posters"
    posters_dir.mkdir(parents=True, exist_ok=True)
    save_path = work / "campaign.cfg"
    prefs_path = work / "prefs.cfg"
    for stale in (save_path, prefs_path):
        if stale.exists():
            stale.unlink()
    env = os.environ.copy()
    env.update(
        RTS_MODE="backend",
        RTS_WEB_SERVICE_PORT=str(port),
        RTS_CAMPAIGN_PROGRESS_PATH=str(save_path),
        RTS_DISPLAY_PREFS=str(prefs_path),
    )
    cmd = [
        godot,
        "--path", str(PROJECT),
        "--position", "-2800,-1700",
        "--resolution", "1920x1080",
        "--quit-after", "600",
        "--script", SCENE,
        "--", str(work), "--capture-tree", "--no-music",
    ]
    _run_hidden(cmd, work / "godot.log", env=env)
    written: list[str] = []
    for name in ("decision-tree-haven", "decision-tree-opening"):
        src = work / f"{name}.png"
        dst = posters_dir / f"{name}.webp"
        if src.exists():
            _run_hidden(
                [ffmpeg, "-nostdin", "-v", "warning", "-y", "-i", str(src), "-quality", "88", str(dst)],
                work / f"{name}_webp.log",
            )
            written.append(str(dst))
    print(f"[OK] Captured {len(written)} Decision Tree console screenshots", flush=True)
    return written


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    parser.add_argument("--ffmpeg", default=shutil.which("ffmpeg") or "ffmpeg")
    parser.add_argument("--ffprobe", default=shutil.which("ffprobe") or "ffprobe")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--only", help="Comma-separated cutscene numbers (e.g. 01,05)")
    parser.add_argument("--workers", type=int, default=3)
    parser.add_argument("--tree-shots", action="store_true")
    args = parser.parse_args()

    out_root = args.output.resolve()
    if out_root.is_relative_to(PROJECT.parents[1]):
        raise ValueError("Cutscene recordings and temporary saves must stay outside the Git checkout")
    out_root.mkdir(parents=True, exist_ok=True)

    selected = CUTSCENES
    if args.only:
        if args.only.strip().lower() == "none":
            selected = []
        else:
            wanted = {x.strip().zfill(2) for x in args.only.split(",") if x.strip()}
            selected = [c for c in CUTSCENES if c["num"] in wanted]

    if args.tree_shots:
        capture_tree_screenshots(out_root, args.godot, args.ffmpeg, 18490)

    results: list[dict] = []
    with ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
        futs = {
            pool.submit(render_one, entry, out_root, args.godot, args.ffmpeg, args.ffprobe, 18410 + idx): entry
            for idx, entry in enumerate(selected)
        }
        for fut in as_completed(futs):
            results.append(fut.result())

    manifest_path = out_root / "cutscenes-manifest.json"
    merged: dict[str, dict] = {}
    if manifest_path.exists():
        for prev in json.loads(manifest_path.read_text(encoding="utf-8")):
            merged[prev["num"]] = prev
    for item in results:
        merged[item["num"]] = item
    ordered = [merged[k] for k in sorted(merged.keys())]
    manifest_path.write_text(json.dumps(ordered, indent=2), encoding="utf-8")
    print(f"Rendered {len(results)} cutscenes ({len(ordered)} total in manifest) -> {manifest_path}", flush=True)


if __name__ == "__main__":
    main()
