#!/usr/bin/env python3
"""Validate the Starfall catalogs with pySHACL and check gameplay IDs."""

import json
from pathlib import Path

from pyshacl import validate
from rdflib import Graph


PROJECT = Path(__file__).resolve().parents[1]
CONFIG = PROJECT / "config"


def checked_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate JSON key {key!r}")
        result[key] = value
    return result


def check_reference(source, target, ids):
    if target not in ids:
        raise ValueError(f"{source}: unknown gameplay ID {target!r}")


def check_gameplay_references(catalogs):
    units = catalogs["units"]
    for identifier, unit in units.items():
        for trainee in unit.get("trains", []):
            check_reference(f"{identifier}.trains", trainee, units)
    for domain in ("campaign-actors", "unit-variants"):
        for identifier, variant in catalogs[domain].items():
            check_reference(f"{identifier}.base_unit", variant["base_unit"], units)
    for identifier, faction in catalogs["factions"].items():
        for field in ("worker", "town_hall", "extractor"):
            check_reference(f"{identifier}.{field}", faction[field], units)
    for identifier, offer in catalogs["starfall-research"].items():
        check_reference(identifier, "research_" + identifier, catalogs["abilities"])
        for requirement in offer["requires"]:
            check_reference(f"{identifier}.requires", requirement, units)
    for identifier in catalogs["ladder-abilities"]:
        check_reference(identifier, identifier, catalogs["abilities"])

    playable_unit_ids = units.keys() | catalogs["campaign-actors"].keys() | catalogs["unit-variants"].keys()
    for identifier, archetype in catalogs["coop-archetypes"].items():
        for index, tier in enumerate(archetype["tiers"]):
            for unit_id in tier:
                check_reference(f"{identifier}.tiers[{index}]", unit_id, playable_unit_ids)
        for field in ("air", "drop"):
            for unit_id in archetype[field]:
                check_reference(f"{identifier}.{field}", unit_id, playable_unit_ids)
    for identifier in catalogs["ladder-movement"]:
        check_reference("ladder-movement", identifier, playable_unit_ids)

    scenario_ids = {
        file.stem for file in (PROJECT / "scenarios").iterdir()
        if file.suffix in (".json", ".jsonld") and file.is_file()
    }
    mission_ids = set()
    for domain in ("campaign-missions", "remaining-campaign-missions"):
        for identifier in catalogs[domain]:
            if identifier in mission_ids:
                raise ValueError(f"{domain}: duplicate campaign mission {identifier!r}")
            check_reference(f"{domain}.id", identifier, scenario_ids)
            mission_ids.add(identifier)
    for identifier, offer in catalogs["mercenaries"].items():
        check_reference(f"{identifier}.unit_id", offer["unit_id"], playable_unit_ids)
        for mission_id in offer["requires_any"]:
            check_reference(f"{identifier}.requires_any", mission_id, mission_ids)


def main():
    graph = Graph()
    catalogs = {}
    iris = set()
    for file in sorted(CONFIG.glob("*.json")):
        document = json.loads(file.read_text(encoding="utf-8"), object_pairs_hook=checked_object)
        index = {}
        for record in document["@graph"]:
            identifier, iri = record["id"], record["@id"]
            if identifier in index or iri in iris:
                raise ValueError(f"{file.name}: duplicate record {identifier!r} / {iri!r}")
            index[identifier] = record
            iris.add(iri)
        catalogs[file.stem] = index
        graph.parse(data=json.dumps(document), format="json-ld")

    shapes = Graph().parse(CONFIG / "starfall.shacl.ttl", format="turtle")
    conforms, _, report = validate(graph, shacl_graph=shapes)
    if not conforms:
        raise SystemExit(report)

    check_gameplay_references(catalogs)
    print(f"Validated {len(iris)} JSON-LD records across {len(catalogs)} Starfall catalogs.")


if __name__ == "__main__":
    main()
