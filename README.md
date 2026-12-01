# macOS Security Compliance Project (mSCP) CNSSI-1253 Baselines

This project creates CNSSI-1253 baselines for the [macOS Security Compliance Project (mSCP)](https://github.com/usnistgov/macos_security) and prepares them for contribution upstream. The `cnssi` tool is built on the sibling [ComplianceKit](../ComplianceKit) package and needs no Python.

Clone [macos_security](https://github.com/usnistgov/macos_security), this repository and ComplianceKit into the same parent folder:

```
Projects/
  ComplianceKit/
  macos_security/
  macos_security_cnssi/
```

Sections, from most to least common:

* [Creating CNSSI-1253 baselines for a new OS release](#creating-cnssi-1253-baselines-for-a-new-os-release)
* [Contributing to usnistgov/macos_security](#contributing-to-usnistgovmacos_security)
* [Using a baseline locally](#using-a-baseline-locally)
* [The CNSSI-1253 control table](#the-cnssi-1253-control-table)
* [Building and testing](#building-and-testing)
* [Project layout](#project-layout)

Every command shows a preview first. Files change only with `--write`, `--apply` or `--output`.

------------------------------------------------------------------------------------------

## Creating CNSSI-1253 baselines for a new OS release

### 1. Plan

```sh
swift run cnssi plan --version 27.0 --platform macOS --platform iOS --platform visionOS
```

Each release is planned for low, moderate and high unless you narrow it with `--level`. A mixed categorization can be planned with `--profile c-high,i-moderate,a-low`. For every baseline, the preview shows:

* the number of rules and sections;
* the mapped controls with no rule, split into *policy and procedures* controls (`XX-1`, met by documentation) and technical controls *without a rule*;
* any **curation required**: selected rules that are variants of one setting, such as `auth_smartcard_certificate_trust_enforce_high` and `…_moderate`.

A matching rule supports a control; it does not by itself establish CNSSI compliance. Assess unmatched controls separately.

### 2. Curate

Record a decision for every reported conflict in `curation/cnssi-1253_<version>.json`. The file is picked up automatically:

```json
{
  "version": "27.0",
  "levels": {
    "high":     { "auth_smartcard_certificate_trust_enforce_moderate": { "included": false, "reason": "…" } },
    "moderate": { "auth_smartcard_certificate_trust_enforce_high":     { "included": false, "reason": "…" } },
    "low":      { "auth_smartcard_certificate_trust_enforce_high":     { "included": false, "reason": "…" } }
  }
}
```

* Each exclusion needs a reason, which is recorded in the bundle's manifest and in pull request reports.
* Decisions under `"all"` apply to every level.
* An entry with `"included": true, "organizationDefinedValue": …` sets an organization-defined value.
* No rule is discarded automatically because of its name.
* The older flat format, `{ "rule_id": "reason" }`, is still read.

### 3. Write the bundles

```sh
swift run cnssi plan --version 27.0 --platform macOS --platform iOS --platform visionOS --write
```

Bundles go to `builds/<platform>_<version>_cnssi-1253/cnssi-1253_<level>/`, for example `builds/macos_27.0_cnssi-1253/cnssi-1253_high/`. Existing bundles are never overwritten. Each bundle contains:

* `baselines/<id>.yaml`: the schema-validated baseline;
* `rules/<section>/<rule>.yaml`: partial rule overlays (CNSSI tag and codes);
* `coverage.json`: control-to-rule coverage, including the classification of each unmatched control;
* `manifest.json`: package version, mSCP revision, rule, schema and mapping hashes, exclusions. The mSCP path is relative, so bundles match on every machine;
* `cnssi.json`: the CNSSI summary (profile, codes per rule, unmatched controls, mapping and curation hashes).

### 4. Compare with the previous release

Every written bundle is recorded in a local SwiftData history (`.compliancekit/history.store`, not committed):

```sh
swift run cnssi history list
swift run cnssi history diff <older-id> <newer-id>
```

The diff lists added and removed rules, newly matched and unmatched controls, changed codes and curation changes.

------------------------------------------------------------------------------------------

## Contributing to usnistgov/macos_security

Two pull requests carry CNSSI-1253 upstream. Both are prepared in your mSCP checkout by `cnssi contribute`. Each one:

* plans macOS, iOS and visionOS at all three levels, because rule files are shared by every platform;
* changes only the CNSSI fields and keeps mSCP's formatting;
* checks every edited file against the checkout's own schemas;
* refuses to write files that changed after planning.

Nothing is committed, pushed or opened for you.

### References pull request: `references.cnss.cnssi-1253`

Every rule a CNSSI-1253 mapping selects gets the codes of the objectives and levels that select it:

```yaml
references:
  cnss:
    cnssi-1253:
      - CH
      - IH
```

The codes are `CH`, `CM`, `CL` (confidentiality), `IH`, `IM`, `IL` (integrity) and `AH`, `AM`, `AL` (availability).

The pull request also needs a groundwork commit in mSCP so the new key is documented and rendered:

* a `cnss.cnssi-1253` entry in `schema/mscp_rule.json`;
* a CNSS model in `classes/references.py`;
* a CNSSI-1253 row in the Markdown, HTML and Typst rule templates and in the spreadsheet columns.

Opening an issue first to agree the key with the maintainers is recommended.

Preview, or write a pull request description:

```sh
swift run cnssi contribute references --version 27.0 --report /tmp/references.md
```

To make one commit per code on a branch you created in `macos_security`, after the groundwork commit:

```sh
scripts/contribute-references.sh ../macos_security 27.0
```

Without the script, `--code CH --apply` updates one code at a time, and `--apply` alone updates all nine.

### Baseline pull request: `cnssi-1253_low`, `cnssi-1253_moderate`, `cnssi-1253_high`

```sh
swift run cnssi contribute baseline --version 27.0 --report /tmp/baselines.md
swift run cnssi contribute baseline --version 27.0 --apply
```

This changes two kinds of files:

* **Rule tags:** the `cnssi-1253_<level>` tags are set to match the curated mapping.
* **Baseline files:** `baselines/<platform>/cnssi-1253_<level>_<platform>_<version>.yaml` is regenerated from the tags with ComplianceKit's tag-based selection, the same way mSCP builds baselines. Only the `profile:` block is replaced; the title, description and authors are kept as they are.

The tool deliberately leaves two kinds of rules unchanged, and the report lists them:

* rules in the Inherent, Permanent, Not Applicable and Supplemental sections, which keep their existing tags;
* rules without NIST 800-53r5 references, which no mapping can evaluate.

------------------------------------------------------------------------------------------

## Using a baseline locally

Install into mSCP's `custom/` folder instead of editing upstream rules. All planned levels are combined, so each custom rule file carries every CNSSI tag at once:

```sh
swift run cnssi install --version 27.0 --platform macOS            # preview
swift run cnssi install --version 27.0 --platform macOS --apply    # writes ../macos_security/custom
```

Render guidance, profiles or scripts straight from a plan, without merging anything:

```sh
swift run cnssi guidance --version 27.0 --platform macOS --level high --artifacts html,pdf,profiles --output /tmp/cnssi-high
```

Available artifacts: `markdown`, `markdownTree`, `html`, `pdf`, `profiles`, `ddm`, `scripts`, `manifest`, `xlsx`.

Convert a legacy bundle's baseline to the current format, for releases the mSCP checkout still supports:

```sh
swift run cnssi migrate builds/tahoe_cnssi-1253/cnssi-1253_high/baseline/cnssi-1253_high.yaml --version 26.0 --id cnssi-1253_high_macos_26.0
```

------------------------------------------------------------------------------------------

## The CNSSI-1253 control table

The [December 22, 2022 CNSSI-1253](/data/cnssi-1253_2022.12.22_pdf/cnssi-1253_2022.12.22.pdf) ([original](https://www.cnss.gov/CNSS/openDoc.cfm?a=SZHyltj%2BEoyvvdQxXXWdzg%3D%3D&b=9C06944A56B509BC53F8266316807AFC1A109C22611F471958A471C18604E0FE0C556DAEB64DE53C957F786C80E60F5E)) is recorded in one canonical file, [`cnssi-1253_controls.csv`](/data/cnssi-1253_2022.12.22_csv/cnssi-1253_controls.csv). It has one row per NIST 800-53r5 control and one column per code, marked `x`, matching the layout of the PDF's tables:

```
800-53r5,CH,CM,CL,IH,IM,IL,AH,AM,AL
AC-1,x,x,x,x,x,x,x,x,x
AC-2,x,x,x,x,x,x,,,
```

The nine per-objective CSVs beside it use the [generate_mapping](https://github.com/usnistgov/macos_security/wiki/Generate-Mapping) format (`cnssi-1253_high,800-53r5` then `IH,AC-2` rows), so mSCP's own script can still read them. The tools refuse to run if the two disagree. To keep them in step:

```sh
swift run cnssi data split --write          # after editing cnssi-1253_controls.csv
swift run cnssi data consolidate --write    # create cnssi-1253_controls.csv from the nine CSVs
```

For a new CNSSI-1253 edition, transcribe the PDF's tables into a new `data/cnssi-1253_<date>_csv/cnssi-1253_controls.csv`, run `data split --write`, and pass `--data` to the commands.

------------------------------------------------------------------------------------------

## Building and testing

Requires Swift 6.2 or later and macOS 14 or later.

* **SwiftPM:** `swift run cnssi --help` lists every command. Run the tests with `swift test`. The integration tests run against the sibling `macos_security` checkout when it is present and never change it.
* **Xcode:** the [Xcode project](macos_security_cnssi.xcodeproj) has shared schemes for `cnssi`, `cnssi-baseline-generator` and `cnssi-merge`. They use the repository root as their working directory and build with ad-hoc signing, so no development team is needed.

The library code uses main-actor isolation by default; pure data types are `nonisolated`. The libraries are:

* `CNSSIWorkflow`: CNSSI policy, including codes and profiles, the control table, curation, planning, bundles, the `custom/` installation and upstream contributions.
* `CNSSICommands`: the command-line interface.

### Deprecated tools

`cnssi-baseline-generator` and `cnssi-merge` still accept their old arguments and print a deprecation warning:

* `generate --apply` now runs `cnssi plan --write`.
* `cnssi-merge` still edits upstream rule files directly. Prefer `cnssi install` or `cnssi contribute`.

The original Python and Swift scripts remain in `scripts/` for historical reproduction.

------------------------------------------------------------------------------------------

## Project layout

* [builds](/builds/): baseline bundles per OS release. Folders from before 27.0 use the legacy layout (`baseline/`, no manifest).
* [curation](/curation/): reviewed curation decisions per release.
* [data](/data/): the CNSSI-1253 PDFs, spreadsheets and control tables.
* [scripts](/scripts/): the pull request helper and historical scripts.
* [Sources](/Sources/) and [Tests](/Tests/): the Swift package.

mSCP receives three uniform baselines: `cnssi-1253_low`, `cnssi-1253_moderate` and `cnssi-1253_high`. Mixed categorizations can be planned and installed locally with `--profile`.
