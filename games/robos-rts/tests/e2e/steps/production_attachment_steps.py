from behave import then, when

from tactical_controls_steps import find_unit
from title_screen_steps import click


@when("the commander cancels reactor lane {lane:d}")
def cancel_reactor_lane(context, lane):
    click(context, 991, 921 + (lane - 1) * 52)


@when("the commander cancels the first waiting reactor job")
def cancel_waiting_reactor_job(context):
    click(context, 1157, 921)


@then('"{name}" runs {count:d} paid production lines')
@then('"{name}" runs {count:d} paid production line')
def active_production_lines(context, name, count):
    producer = find_unit(context, name)
    assert producer["production_active_slots"] == count, producer
    assert sum(progress > 0 for progress in producer["production_progress"]) == count, producer


@then('"{name}" has {hp:d} HP and {seconds:d} seconds of Surge')
def surge_health_and_time(context, name, hp, seconds):
    unit = find_unit(context, name)
    assert (unit["hp"], unit["surge_timer"]) == (hp, seconds), unit


@then('"{name}" is airborne with {count:d} reserved jobs')
@then('"{name}" is airborne with {count:d} reserved job')
def airborne_queue(context, name, count):
    producer = find_unit(context, name)
    assert producer["airborne"] and producer["production_queue_len"] == count, producer
    assert producer.get("production_active_slots", 0) == 0, producer


@then('the landing preview at ({x:d}, {y:d}) is captured as "{name}"')
def capture_landing_preview(context, x, y, name):
    context.client.ui(hover=context.client.project((x, y))[0])
    try:
        result = context.client.screenshot(str(context.reports_dir / f"{name}.png"))
        assert result["ok"], result
    finally:
        context.client.ui(hover=None)


@then('"{name}" is grounded with a "{unit_type}" attached')
def grounded_attachment(context, name, unit_type):
    producer = find_unit(context, name)
    assert not producer.get("airborne", False), producer
    attachment = next(unit for unit in context.client.get_observation()["units"]
                      if unit["tag"] == producer["attachment_tag"])
    assert attachment["unit_type"] == unit_type and attachment["attachment_parent_tag"] == producer["tag"], attachment
