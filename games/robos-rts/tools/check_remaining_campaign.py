"""Run campaign checks and reject Godot script errors even if it exits zero."""
from pathlib import Path
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--godot', default=shutil.which('godot') or shutil.which('godot4'))
    parser.add_argument('--placement', action='store_true', help='Also complete paid builds on the fifteen new maps in peaceful fixtures')
    parser.add_argument('--regressions', action='store_true', help='Also check the existing frontier and mineral-walking systems')
    parser.add_argument('--output', type=Path, help='Override the ignored report directory for an independent run')
    args = parser.parse_args()
    if not args.godot:
        parser.error('Pass --godot with the Godot 4.3 executable path')
    game = Path(__file__).resolve().parents[1]
    output = args.output or game / 'tests/e2e/reports/remaining-campaign-checks'
    output.mkdir(parents=True, exist_ok=True)
    suites = ['tests/test_remaining_campaign.gd', 'tests/test_remaining_campaign_rules.gd',
              'tests/test_remaining_campaign_routes.gd', 'tests/test_campaign_staging.gd',
              'tests/test_campaign_pickups.gd']
    if args.placement:
        suites.append('tests/e2e/test_remaining_campaign_placement.gd')
    if args.regressions:
        suites.extend(['tests/test_frontier_campaign.gd', 'tests/test_mineral_walking.gd',
                       'tests/test_mineral_saturation.gd'])
    results = []
    for number, suite in enumerate(suites):
        started = time.monotonic()
        environment = dict(os.environ, RTS_WEB_SERVICE_PORT=str(18300 + number))
        try:
            result = subprocess.run([args.godot, '--headless', '--path', str(game), '--script', 'res://' + suite],
                                    capture_output=True, text=True, encoding='utf-8', errors='replace',
                                    env=environment, timeout=1200)
            log = result.stdout + result.stderr
            passed = result.returncode == 0 and not re.search(r'(?:SCRIPT ERROR:|^ERROR:|\bFAIL:)', log, re.M)
        except subprocess.TimeoutExpired:
            log, passed = 'Check exceeded twenty wall-clock minutes.\n', False
        (output / (Path(suite).stem + '.log')).write_text(log, encoding='utf-8')
        row = dict(suite=suite, passed=passed, wall_seconds=round(time.monotonic() - started, 2))
        results.append(row)
        print(('PASS' if passed else 'FAIL'), suite, f"{row['wall_seconds']}s", flush=True)
        (output / 'results.json').write_text(json.dumps(dict(passed=all(x['passed'] for x in results), results=results), indent=2) + '\n', encoding='utf-8')
    return int(not all(x['passed'] for x in results))


if __name__ == '__main__':
    sys.exit(main())
