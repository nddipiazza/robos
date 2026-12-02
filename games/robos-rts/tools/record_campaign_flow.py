"""Record ONE isolated campaign-flow pilot. Combat is explicitly replaced by all-bonus wins."""
from __future__ import annotations

import argparse
from datetime import datetime
import html
import json
import os
from pathlib import Path
import shutil
import subprocess

PROJECT = Path(__file__).resolve().parents[1]
SCENE = "res://tests/e2e/record_campaign_flow.gd"


def timestamp(seconds: float) -> str:
    millis = round(seconds * 1000)
    return f"{millis // 3600000:02}:{millis // 60000 % 60:02}:{millis // 1000 % 60:02}.{millis % 1000:03}"


def run(command: list[str], log: Path, env: dict | None = None, timeout: int = 3600) -> None:
    options = {}
    if os.name == "nt":
        startup = subprocess.STARTUPINFO()
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = subprocess.SW_HIDE
        options.update(startupinfo=startup, creationflags=subprocess.CREATE_NO_WINDOW)
    with log.open("wb") as stream:
        process = subprocess.Popen(command, cwd=PROJECT, env=env, stdout=stream,
                                   stderr=subprocess.STDOUT, **options)
        try:
            code = process.wait(timeout=timeout)
        except BaseException:
            process.kill()
            process.wait()
            raise
    if code:
        raise RuntimeError(f"Command failed ({code}); see {log}")


def artifacts(output: Path, video: Path, report: dict, duration: float) -> None:
    events = report["events"]
    vtt = ["WEBVTT", ""]
    for index, event in enumerate(events):
        start = event["seconds"]
        end = min(duration, events[index + 1]["seconds"] if index + 1 < len(events) else duration)
        if end - start < 0.1:
            continue
        vtt.extend([f"{timestamp(start)} --> {timestamp(end)}", event["caption"], ""])
    (output / "campaign-flow.vtt").write_text("\n".join(vtt), encoding="utf-8")
    rows = []
    for event in events:
        if event["event"] in {"mission_awarded", "purchased", "ending"}:
            rows.append(f"| {timestamp(event['seconds'])} | {event['caption']} |")
    summary = (f"# Campaign-flow pilot\n\n{report['scope']}. This is not a combat playthrough.\n\n"
               f"Result: **{'PASS' if report['passed'] else 'FAIL'}**. "
               f"{report['mission_launches']} missions; finale threat: {report['final_threat']}; "
               f"research mask: {report['mask']:04b}.\n\n"
               "Every navigation and purchase uses visible controls and synthetic mouse/keyboard input. "
               "Only mission outcomes are substituted by the test fixture. User saves are untouched.\n\n"
               "| Video time | Verified event |\n|---|---|\n" + "\n".join(rows) + "\n")
    (output / "walkthrough.md").write_text(summary, encoding="utf-8")
    chapters = "\n".join(
        f'<button onclick="v.currentTime={event["seconds"]};v.play()">'
        f'{timestamp(event["seconds"])[:8]} · {html.escape(event["caption"])}</button>'
        for event in events if event["event"] in {"mission_awarded", "purchased", "ending"}
    )
    (output / "index.html").write_text(f"""<!doctype html><meta charset="utf-8">
<title>Starfall Command — campaign flow pilot</title>
<style>body{{background:#10151b;color:#f2f5f8;font:16px system-ui;max-width:1100px;margin:2rem auto}}
video{{width:100%}}button{{display:block;background:#202e3a;color:inherit;border:0;margin:.4rem 0;padding:.6rem;cursor:pointer}}</style>
<h1>Campaign flow pilot</h1><p>Missions auto-completed with all bonuses. Review this one before recording the remaining branches.</p>
<video id="v" src="{html.escape(video.name)}" controls preload="metadata"><track kind="captions" src="campaign-flow.vtt" srclang="en" label="Test actions"></video>
<h2>Chapters</h2>{chapters}""", encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    parser.add_argument("--ffmpeg", default=shutil.which("ffmpeg") or "ffmpeg")
    parser.add_argument("--ffprobe", default=shutil.which("ffprobe") or "ffprobe")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--mask", type=int, choices=range(16), default=0)
    parser.add_argument("--finale", choices=("air", "tunnels"), default="air")
    parser.add_argument("--fast", action="store_true", help="Rendered input/regression check; no video")
    parser.add_argument("--port", type=int, default=18351)
    args = parser.parse_args()
    output = (args.output or Path.home() / ".robos/development/walkthroughs/starfall-campaign-flow" /
              datetime.now().strftime("pilot-%Y%m%d-%H%M%S")).resolve()
    if output.is_relative_to(PROJECT.parents[1]):
        raise ValueError("Recordings and test saves must stay outside the Git checkout")
    output.mkdir(parents=True, exist_ok=True)
    save = output / "campaign.cfg"
    if save.exists():
        raise ValueError(f"Refusing to overwrite an existing test campaign: {save}")
    env = os.environ.copy()
    env.update(RTS_MODE="backend", RTS_WEB_SERVICE_PORT=str(args.port),
               RTS_CAMPAIGN_PROGRESS_PATH=str(save))
    movie = output / "capture.avi"
    command = [args.godot, "--path", str(PROJECT), "--position", "-2600,-1600",
               "--resolution", "1280x720", "--fixed-fps", "30", "--quit-after", "108000"]
    if not args.fast:
        command += ["--write-movie", str(movie)]
    command += ["--script", SCENE, "--", str(output), f"--mask={args.mask}", f"--finale={args.finale}"]
    if args.fast:
        command.append("--fast")
    (output / "invocation.json").write_text(json.dumps(command, indent=2), encoding="utf-8")
    print(f"Campaign flow output: {output}", flush=True)
    run(command, output / "godot.log", env)
    report_path = output / "report.json"
    if not report_path.exists():
        raise RuntimeError(f"No completion report; see {output / 'godot.log'}")
    report = json.loads(report_path.read_text(encoding="utf-8"))
    log = (output / "godot.log").read_text(encoding="utf-8", errors="replace")
    if not report["passed"] or "SCRIPT ERROR:" in log:
        raise RuntimeError(f"Campaign flow failed: {report['failures']}; see {output}")
    if args.fast:
        print(f"PASS: {report['mission_launches']} missions; {len(report['profile']['upgrades'])} upgrades", flush=True)
        return
    video = output / "Starfall Command - Campaign Flow Pilot.mp4"
    run([args.ffmpeg, "-nostdin", "-v", "warning", "-y", "-i", str(movie),
         "-map", "0:v:0", "-map", "0:a:0", "-c:v", "libx264", "-preset", "fast", "-crf", "19",
         "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", str(video)],
        output / "encoding.log")
    probe = subprocess.run([args.ffprobe, "-v", "error", "-show_streams", "-show_format", "-of", "json", str(video)],
                           capture_output=True, text=True, check=True)
    metadata = json.loads(probe.stdout)
    (output / "media-metadata.json").write_text(probe.stdout, encoding="utf-8")
    if {s["codec_type"] for s in metadata["streams"]} != {"video", "audio"}:
        raise RuntimeError("Recording must have both video and audio")
    artifacts(output, video, report, float(metadata["format"]["duration"]))
    print(f"PASS: {video}", flush=True)


if __name__ == "__main__":
    main()
