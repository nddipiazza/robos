import json
from statistics import median

from behave import then

from tactical_controls_steps import find_unit


@then('"{name}" has {seconds:f} seconds of Surge remaining')
def surge_time_remaining(context, name, seconds):
    unit = find_unit(context, name)
    assert unit["surge_timer"] == seconds, unit


@then('"{boosted}" has traveled {ratio:f} times as far east as "{control}" from x {start:d}')
def compare_movement(context, boosted, control, ratio, start):
    boosted_dx = find_unit(context, boosted)["pos"]["x"] - start
    control_dx = find_unit(context, control)["pos"]["x"] - start
    assert control_dx > 0, f"{control} did not move east"
    assert abs(boosted_dx / control_dx - ratio) <= 0.05, (boosted_dx, control_dx)


def shot_ticks(observation, attacker, target):
    return [
        event["tick"]
        for event in observation["recent_events"]
        if event["type"] == "weapon_fire"
        and event["attacker_tag"] == attacker
        and event["target_tag"] == target
    ]


@then('"{boosted}" fires at "{boosted_target}" with shorter shot intervals than "{control}" at "{control_target}"')
def compare_fire_rates(context, boosted, boosted_target, control, control_target):
    observation = context.client.get_observation()
    tags = {unit["id"]: unit["tag"] for unit in observation["units"]}
    boosted_ticks = shot_ticks(observation, tags[boosted], tags[boosted_target])
    control_ticks = shot_ticks(observation, tags[control], tags[control_target])
    assert len(control_ticks) >= 3, control_ticks
    assert len(boosted_ticks) > len(control_ticks), (boosted_ticks, control_ticks)
    # Compare consecutive reports so a shorter opening windup cannot pass by itself.
    boosted_interval = median(b - a for a, b in zip(boosted_ticks, boosted_ticks[1:]))
    control_interval = median(b - a for a, b in zip(control_ticks, control_ticks[1:]))
    assert abs(control_interval / boosted_interval - 1.5) <= 0.10, (boosted_ticks, control_ticks)


@then('the Surge checkpoint "{checkpoint}" is captured')
def capture_surge_checkpoint(context, checkpoint):
    output = context.reports_dir / "rifleman-surge"
    output.mkdir(exist_ok=True)
    ui = context.client.ui(banner=0, clear_messages=True, hover=[1450, 820])
    assert ui["ok"], ui
    observation = context.client.get_observation()
    proof = {
        "tick": observation["tick"],
        "units": {
            unit["id"]: {
                "tag": unit["tag"],
                "hp": unit["hp"],
                "position": unit["pos"],
                "surge_timer": unit["surge_timer"],
            }
            for unit in observation["units"]
        },
        "weapon_fire": [
            event for event in observation["recent_events"] if event["type"] == "weapon_fire"
        ],
    }
    screenshot = context.client.screenshot(str(output / f"{checkpoint}.png"))
    assert screenshot["ok"], screenshot
    (output / f"{checkpoint}.json").write_text(json.dumps(proof, indent=2) + "\n", encoding="utf-8")
