#!/usr/bin/env python3
"""Validate the Starfall catalogs with pySHACL and check gameplay IDs."""

import json
from pathlib import Path

from pyshacl import validate
from rdflib import Graph


CONFIG = Path(__file__).resolve().parents[1] / "config"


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
    for identifier, ability in catalogs["ladder-abilities"].items():
        check_reference(identifier, ability["id"], catalogs["abilities"])
    print(f"Validated {len(iris)} JSON-LD records across {len(catalogs)} Starfall catalogs.")


if __name__ == "__main__":
    main()
