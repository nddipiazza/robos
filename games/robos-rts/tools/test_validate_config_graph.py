"""Prove that malformed gameplay inputs fail the offline KGraph check."""

import json
import re
import shutil
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import validate_config_graph as validator


class ConfigValidationTest(unittest.TestCase):
    def test_rejects_configs_that_used_to_pass_the_table_shape(self):
        cases = [
            ("coop-difficulties", "hard", ("tech_cap",), None, SystemExit, "robos:tech_cap"),
            ("coop-lanes", "SW", ("entry",), None, SystemExit, "robos:entry"),
            ("coop-archetypes", "directorate_bio", ("air", 0), "unknown_air_unit", ValueError, "directorate_bio.air"),
            ("coop-mutator-definitions", "fleet_claws", ("pressure",), None, SystemExit, "robos:pressure"),
            ("campaign-missions", "campaign-cut-the-signal", ("id",), "campaign-misspelled", ValueError, "campaign-misspelled"),
            ("remaining-campaign-missions", "campaign-cinder-haven", ("title",), None, SystemExit, "robos:title"),
            ("mercenaries", "merc_roadwardens", ("unit_id",), "unknown_worker", ValueError, "merc_roadwardens.unit_id"),
            ("attack-effects", "rifleman", ("kind",), None, SystemExit, "robos:kind"),
            ("ladder-movement", "needlewing", ("profile", "x"), None, SystemExit, "robos:x"),
            ("ladder-research", "BURROW_RESEARCH", ("crystal",), -50, SystemExit, "robos:crystal"),
        ]
        with TemporaryDirectory() as directory:
            config = Path(directory) / "config"
            shutil.copytree(validator.CONFIG, config)
            with patch.object(validator, "CONFIG", config):
                validator.main()
                for file, identifier, path, replacement, error_type, message in cases:
                    with self.subTest(file=file, identifier=identifier, path=path):
                        self.check_rejection(config, file, identifier, path, replacement, error_type, message)

    def check_rejection(self, config, file, identifier, path, replacement, error_type, message):
        catalog = config / f"{file}.json"
        original = catalog.read_text(encoding="utf-8")
        document = json.loads(original)
        fields = next(record for record in document["@graph"] if record["id"] == identifier)
        for key in path[:-1]:
            fields = fields[key]
        field = path[-1]
        if replacement is None:
            fields[f"typo_{field}"] = fields.pop(field)
        else:
            fields[field] = replacement
        try:
            catalog.write_text(json.dumps(document), encoding="utf-8")
            with self.assertRaisesRegex(error_type, re.escape(message)):
                validator.main()
        finally:
            catalog.write_text(original, encoding="utf-8")


if __name__ == "__main__":
    unittest.main()
