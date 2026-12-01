import json
from pathlib import Path
import tempfile
import unittest

from jetbrains_sdk_metadata import select_tested_sdk


class JetBrainsSdkMetadataTests(unittest.TestCase):
    def setUp(self):
        workspace = tempfile.TemporaryDirectory()
        self.addCleanup(workspace.cleanup)
        self.root = Path(workspace.name)
        self.metadata = self.root / "build" / "verification-metadata"
        self.metadata.mkdir(parents=True)
        self.tested = self.descriptor("tested", "263.8311.30")
        self.verified = self.descriptor("verified", "263.8311.30")
        self.record("test", self.tested)
        self.record("verifier", self.verified)

    def descriptor(self, directory, build, product="IC", java=25):
        path = self.root / "caches" / directory / "ideaIC-LATEST-EAP-SNAPSHOT" / "product-info.json"
        path.parent.mkdir(parents=True)
        path.write_text(json.dumps({
            "version": "2026.3.1",
            "buildNumber": build,
            "productCode": product,
            "minRequiredJavaVersion": java,
        }), encoding="utf-8")
        return path

    def record(self, task, *paths):
        (self.metadata / f"{task}-product-info.paths").write_text(
            "".join(f"{path}\n" for path in paths), encoding="utf-8"
        )

    def test_only_recorded_sdk_is_used_with_multiple_cache_builds(self):
        self.descriptor("older", "263.8311.20")
        self.descriptor("newer", "263.8311.100")
        source, descriptor = select_tested_sdk(self.metadata, "IC")
        self.assertEqual(source, self.tested)
        self.assertEqual(descriptor["buildNumber"], "263.8311.30")

    def test_verifier_may_also_run_against_the_minimum_supported_platform(self):
        minimum = self.descriptor("minimum", "251.25410.109")
        self.record("verifier", minimum, self.verified)
        self.assertEqual(select_tested_sdk(self.metadata, "IC")[0], self.tested)

    def test_verifier_for_a_different_build_cannot_supply_test_evidence(self):
        other = self.descriptor("different-build", "263.8311.100")
        self.record("verifier", other)
        with self.assertRaisesRegex(ValueError, "does not match any verified IDE"):
            select_tested_sdk(self.metadata, "IC")

    def test_same_build_with_different_metadata_is_rejected(self):
        other = self.descriptor("different-descriptor", "263.8311.30", java=21)
        self.record("verifier", other)
        with self.assertRaisesRegex(ValueError, "does not match any verified IDE"):
            select_tested_sdk(self.metadata, "IC")

    def test_wrong_product_is_rejected(self):
        other = self.descriptor("wrong-product", "263.8311.30", product="PC")
        self.record("test", other)
        self.record("verifier", other)
        with self.assertRaisesRegex(ValueError, "unexpected product code"):
            select_tested_sdk(self.metadata, "IC")

    def test_missing_or_ambiguous_test_evidence_is_rejected(self):
        self.record("test", self.tested, self.verified)
        with self.assertRaisesRegex(ValueError, "exactly one"):
            select_tested_sdk(self.metadata, "IC")
        (self.metadata / "test-product-info.paths").unlink()
        with self.assertRaisesRegex(ValueError, "missing IDE task evidence"):
            select_tested_sdk(self.metadata, "IC")

    def test_empty_verifier_evidence_is_rejected(self):
        self.record("verifier")
        with self.assertRaisesRegex(ValueError, "invalid IDE task evidence"):
            select_tested_sdk(self.metadata, "IC")
