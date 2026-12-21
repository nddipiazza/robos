import json

from behave import then, when

from tactical_controls_steps import find_unit


@then('"{unit}" passes alongside "{building}" with at least {clearance:f} units of lateral clearance')
def detour_clears_footprint(context, unit, building, clearance):
    mover = find_unit(context, unit)["pos"]
    obstacle = find_unit(context, building)["pos"]
    # Either side is valid when the projected click lands on a grid boundary.
    assert abs(mover["x"] - obstacle["x"]) <= 1.0, (mover, obstacle)
    assert abs(mover["y"] - obstacle["y"]) >= clearance, (mover, obstacle)


@when('the commander saves pathfinding checkpoint "{checkpoint}"')
def capture_pathfinding_checkpoint(context, checkpoint):
    output = context.reports_dir / "pathfinding-chapter"
    output.mkdir(exist_ok=True)
    ui = context.client.ui(banner=0, clear_messages=True, hover=[1450, 820])
    assert ui["ok"], ui
    observation = context.client.get_observation()
    proof = {
        "tick": observation["tick"],
        "path_feedback": ui["state"].get("path_feedback", []),
        "units": {
            unit["id"]: {
                "type": unit["unit_type"],
                "position": unit["pos"],
                "orders": unit["orders"],
            }
            for unit in observation["units"]
            if unit["owner"] == 1
        },
    }
    screenshot = context.client.screenshot(str(output / f"{checkpoint}.png"))
    assert screenshot["ok"], screenshot
    (output / f"{checkpoint}.json").write_text(
        json.dumps(proof, indent=2) + "\n", encoding="utf-8"
    )
