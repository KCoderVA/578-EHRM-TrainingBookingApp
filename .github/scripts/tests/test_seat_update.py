# Copyright 2026-12-23 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from seat_update import normalize_taken


class NormalizeTakenTests(unittest.TestCase):
    def setUp(self):
        self.sessions = [
            {
                "sc": "Patient Accounting",
                "d": "2027-02-22",
                "st": "08:30",
                "rnum": "888",
                "cap": 10,
            },
            {
                "sc": "Coding Health Information Management",
                "d": "2027-02-24",
                "st": "15:00",
                "rnum": "888",
                "cap": 10,
            },
        ]

    def test_unique_class_date_room_match_canonicalizes_and_sums(self):
        clean, normalized = normalize_taken(
            [
                {"key": "Patient Accounting|2027-02-22|08:30|888", "n": 4},
                {"key": "Patient Accounting|2027-02-22|07:30|888", "n": 1},
            ],
            self.sessions,
        )

        self.assertEqual(
            clean,
            [{"key": "Patient Accounting|2027-02-22|08:30|888", "n": 5}],
        )
        self.assertEqual(
            normalized,
            [
                (
                    "Patient Accounting|2027-02-22|07:30|888",
                    "Patient Accounting|2027-02-22|08:30|888",
                )
            ],
        )

    def test_new_allergist_alias_from_later_issue_is_canonicalized(self):
        sessions = [
            {
                "sc": "Allergist",
                "d": "2027-02-22",
                "st": "08:00",
                "rnum": "221",
                "cap": 10,
            }
        ]
        clean, normalized = normalize_taken(
            [{"key": "Allergist|2027-02-22|07:00|221", "n": 1}],
            sessions,
        )

        self.assertEqual(
            clean,
            [{"key": "Allergist|2027-02-22|08:00|221", "n": 1}],
        )
        self.assertEqual(
            normalized,
            [("Allergist|2027-02-22|07:00|221", "Allergist|2027-02-22|08:00|221")],
        )

    def test_unknown_and_ambiguous_keys_are_rejected(self):
        with self.assertRaisesRegex(SystemExit, "no matching session"):
            normalize_taken(
                [{"key": "Missing|2027-02-22|08:30|888", "n": 1}],
                self.sessions,
            )

        ambiguous = self.sessions + [
            {
                "sc": "Patient Accounting",
                "d": "2027-02-22",
                "st": "09:30",
                "rnum": "888",
                "cap": 10,
            }
        ]
        with self.assertRaisesRegex(SystemExit, "multiple matching sessions"):
            normalize_taken(
                [{"key": "Patient Accounting|2027-02-22|07:30|888", "n": 1}],
                ambiguous,
            )

    def test_combined_counts_cannot_exceed_capacity(self):
        with self.assertRaisesRegex(SystemExit, "exceeds capacity"):
            normalize_taken(
                [
                    {"key": "Patient Accounting|2027-02-22|08:30|888", "n": 10},
                    {"key": "Patient Accounting|2027-02-22|07:30|888", "n": 1},
                ],
                self.sessions,
            )

    def test_duplicate_raw_keys_are_rejected(self):
        entry = {"key": "Patient Accounting|2027-02-22|08:30|888", "n": 1}
        with self.assertRaisesRegex(SystemExit, "Duplicate key"):
            normalize_taken([entry, entry], self.sessions)


if __name__ == "__main__":
    unittest.main()
