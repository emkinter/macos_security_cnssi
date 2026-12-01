# cnssi-1253 baseline updates

## Summary

The 27.0 `cnssi-1253_high`, `cnssi-1253_moderate` and `cnssi-1253_low` baselines for macOS and iOS don't match the CNSSI-1253 control selections:

- **Smartcard:** every macOS level lists both smartcard certificate trust variants, which configure the same setting in conflicting ways.
- **Missing rules:** 13 rules whose NIST SP 800-53 Rev. 5 references are selected by CNSSI-1253 are missing from the CNSSI baselines because they lack `cnssi-1253_*` tags. 11 are on iOS, 1 is on macOS, and 1 is on both.
- **Low:** one macOS rule that CNSSI-1253 selects at low is tagged only for moderate and high.

I'd like to open a pull request that corrects the rule tags and regenerates the affected baselines. This issue documents each change and its source so the mapping can be reviewed first.

## Source and method

- **Source:** CNSSI No. 1253, *Categorization and Control Selection for National Security Systems* (December 22, 2022). It selects NIST SP 800-53 Rev. 5 controls for each security objective and impact level.
- **Keys:** this issue uses one key per objective and level:

  | | High | Moderate | Low |
  |---|---|---|---|
  | Confidentiality | CH | CM | CL |
  | Integrity | IH | IM | IL |
  | Availability | AH | AM | AL |

- **Rule:** a rule belongs in `cnssi-1253_<level>` when at least one of its `references.nist.800-53r5` controls is selected by CNSSI-1253 at that level for confidentiality, integrity or availability:
  - `cnssi-1253_high`: any of CH, IH or AH
  - `cnssi-1253_moderate`: any of CM, IM or AM
  - `cnssi-1253_low`: any of CL, IL or AL
- **Generation:** the baselines are then regenerated from the `cnssi-1253_*` tags, the same way mSCP builds every baseline.

## Affected baselines

| Baseline | Rules after | Added | Removed |
|---|---|---|---|
| `cnssi-1253_high_macos_27.0` | 270 | 2 | 1 |
| `cnssi-1253_moderate_macos_27.0` | 259 | 2 | 1 |
| `cnssi-1253_low_macos_27.0` | 251 | 3 | 1 |
| `cnssi-1253_high_ios_27.0` | 114 | 11 | 0 |
| `cnssi-1253_moderate_ios_27.0` | 114 | 11 | 0 |
| `cnssi-1253_low_ios_27.0` | 114 | 11 | 0 |

The visionOS 27.0 CNSSI baselines were checked and need no changes.

## 1. Smartcard certificate trust: keep one variant per level

The variants are `auth_smartcard_certificate_trust_enforce_high` and `auth_smartcard_certificate_trust_enforce_moderate`. Both are currently tagged `cnssi-1253_high`, `cnssi-1253_moderate` and `cnssi-1253_low`, so every macOS CNSSI baseline includes both. They set the same smartcard certificate trust value differently, so a baseline containing both is contradictory.

Both rules reference the same controls:

| 800-53r5 | CNSSI-1253 keys | Levels selected |
|---|---|---|
| IA-5(2) | CH, CM, IH, IM | high, moderate |
| SC-17 | CH, CM, CL, IH, IM, IL | high, moderate, low |

The 800-53r5 references alone can't decide which variant a level should use. The pull request therefore follows mSCP's own NIST 800-53r5 baselines:

| Level | Keep | Remove tag from | Reason |
|---|---|---|---|
| high | `…_high` | `…_moderate` | Matches `800-53r5_high_macos_27.0`. Hard revocation checking. |
| moderate | `…_moderate` | `…_high` | Matches `800-53r5_moderate_macos_27.0`. Soft revocation checking: authentication still succeeds when the OCSP or CRL server can't be reached. |
| low | `…_moderate` | `…_high` | `800-53r5_low_macos_27.0` contains neither variant, but CNSSI-1253 selects SC-17 at low (CL, IL). The moderate variant is the less restrictive setting. |

Tag changes:

- `auth_smartcard_certificate_trust_enforce_high`: remove `cnssi-1253_moderate` and `cnssi-1253_low`
- `auth_smartcard_certificate_trust_enforce_moderate`: remove `cnssi-1253_high`

**Question for maintainers:** is `…_moderate` the right choice for low, or should low include neither variant, as `800-53r5_low` does?

## 2. Rules mapped to CNSSI-1253 controls but missing CNSSI tags

Each rule below has 800-53r5 references that CNSSI-1253 selects at all three levels, but no `cnssi-1253_*` tags. Most of them already have `800-53r5_*` tags.

The pull request adds `cnssi-1253_high`, `cnssi-1253_moderate` and `cnssi-1253_low` to each of them.

| Rule | Platforms | 800-53r5 | CNSSI-1253 keys |
|---|---|---|---|
| `os_airprint_credential_storage_disable` | iOS | CM-6 | IH, IM, IL |
| `os_airprint_force_trusted_TLS` | iOS | AC-17(2) | CH, CM, CL, IH, IM, IL |
| `os_automatic_app_download_disable` | iOS | CM-7 | CH, CM, CL, IH, IM, IL |
| | | CM-7(1) | CH, CM, CL, IH, IM, IL |
| `os_background_security_improvement_install_enable` | macOS, iOS | CM-11 | CH, CM, CL, IH, IM, IL |
| | | SI-2 | IH, IM, IL |
| `os_enterprise_books_disable` | iOS | CM-6 | IH, IM, IL |
| `os_facetime_disable` | iOS | CM-6 | IH, IM, IL |
| | | CM-7 | CH, CM, CL, IH, IM, IL |
| `os_hide_apps_disable` | iOS | CM-7 | CH, CM, CL, IH, IM, IL |
| | | CM-7(1) | CH, CM, CL, IH, IM, IL |
| | | SC-7(10) | CH, CM, CL |
| `os_ibeacon_airprint_disable` | iOS | CM-6 | IH, IM, IL |
| `os_movie_content_allowed` | iOS | CM-7 | CH, CM, CL, IH, IM, IL |
| `os_safari_disable` | iOS | CM-7 | CH, CM, CL, IH, IM, IL |
| | | CM-7(1) | CH, CM, CL, IH, IM, IL |
| `os_tv_content_allowed` | iOS | CM-7 | CH, CM, CL, IH, IM, IL |
| `system_settings_softwareupdate_current` | macOS | SI-2 | IH, IM, IL |

## 3. Admin group membership: add to low

`system_settings_admin_group_membership_defined` (macOS) is tagged `cnssi-1253_high` and `cnssi-1253_moderate` but not `cnssi-1253_low`:

| 800-53r5 | CNSSI-1253 keys | Levels selected |
|---|---|---|
| AC-6(5) | CH, CM, CL, IH, IM, IL | high, moderate, low |

NIST SP 800-53B doesn't select AC-6(5) at low, which is why the rule has no `800-53r5_low` tag. CNSSI-1253 does select it at low, for both confidentiality and integrity. The pull request adds `cnssi-1253_low`.

## Changes per baseline

**macOS**

- **`cnssi-1253_high_macos_27.0`**
  - adds `os_background_security_improvement_install_enable` and `system_settings_softwareupdate_current`
  - removes `auth_smartcard_certificate_trust_enforce_moderate`
- **`cnssi-1253_moderate_macos_27.0`**
  - adds `os_background_security_improvement_install_enable` and `system_settings_softwareupdate_current`
  - removes `auth_smartcard_certificate_trust_enforce_high`
- **`cnssi-1253_low_macos_27.0`**
  - adds `os_background_security_improvement_install_enable`, `system_settings_admin_group_membership_defined` and `system_settings_softwareupdate_current`
  - removes `auth_smartcard_certificate_trust_enforce_high`

**iOS:** `cnssi-1253_high_ios_27.0`, `cnssi-1253_moderate_ios_27.0` and `cnssi-1253_low_ios_27.0` each add the same 11 rules and remove none:

- `os_airprint_credential_storage_disable`, `os_airprint_force_trusted_TLS`, `os_ibeacon_airprint_disable`
- `os_automatic_app_download_disable`, `os_enterprise_books_disable`, `os_hide_apps_disable`
- `os_background_security_improvement_install_enable`
- `os_facetime_disable`, `os_safari_disable`
- `os_movie_content_allowed`, `os_tv_content_allowed`

## Files in the pull request

- **15 rule files:** changes only to their `tags:` lists. No other key is touched.
- **6 baseline files:** `src/mscp/data/baselines/{macos,ios}/cnssi-1253_{high,moderate,low}_<platform>_27.0.yaml`. Only the `profile:` block changes; the title, description, authors and other keys stay byte for byte.

## Out of scope

- **Fixed sections:** rules in the Inherent, Permanent, Not Applicable and Supplemental sections keep their current CNSSI tags.
- **Rules without 800-53r5 references:** the 69 rules below have no `references.nist.800-53r5` entries, so no CNSSI-1253 mapping can evaluate them. They are unchanged. Some may belong in the CNSSI baselines once 800-53r5 references are added, which could be a separate issue.

<details>
<summary>69 rules without 800-53r5 references</summary>

- `os_airprint_disable`
- `os_anti_virus_installed`
- `os_application_deny_list`
- `os_auto_correction_disable`
- `os_camera_disable`
- `os_device_name_change_disable`
- `os_directory_services_configured`
- `os_esim_transfers_disable`
- `os_exchange_SMIME_encryption_certificate_overwrite_disable`
- `os_exchange_SMIME_encryption_default_certificate_overwrite_enable`
- `os_exchange_SMIME_encryption_enforce`
- `os_exchange_SMIME_encryption_per_message_disable`
- `os_exchange_SMIME_signing_certificate_overwrite_disable`
- `os_exchange_SMIME_signing_enabled`
- `os_exchange_SMIME_signing_overwrite_disable`
- `os_exchange_mail_recents_sync_disable`
- `os_exchange_notes_disable`
- `os_exchange_notes_user_override_disable`
- `os_exchange_peraccountVPN`
- `os_exchange_reminders_disable`
- `os_exchange_reminders_user_override_disable`
- `os_external_apfs_hfs_volumes_encrypted`
- `os_guest_folder_removed`
- `os_internal_apfs_volumes_encrypted`
- `os_library_validation_enabled`
- `os_live_text_disable`
- `os_mail_block_remote_content`
- `os_mobile_file_integrity_enable`
- `os_network_known_only`
- `os_password_autofill_disable`
- `os_predictive_keyboard_disable`
- `os_rcs_messaging_disable`
- `os_safari_advertising_privacy_protection_enable`
- `os_safari_clear_history_disable`
- `os_safari_cookies_set`
- `os_safari_force_fraud_warning_enable`
- `os_safari_javascript_disable`
- `os_safari_open_safe_downloads_disable`
- `os_safari_popups_disable`
- `os_safari_prevent_cross-site_tracking_enable`
- `os_safari_private_browsing_disable`
- `os_safari_show_full_website_address_enable`
- `os_safari_show_status_bar_enabled`
- `os_safari_warn_fraudulent_website_enable`
- `os_screen_observation_remote_disable`
- `os_screen_observation_unprompted_disable`
- `os_sleep_and_display_sleep_apple_silicon_enable`
- `os_software_update_deferral`
- `os_ssl_for_exchange_activesync_enable`
- `os_sudo_timeout_configure`
- `os_system_wide_applications_configure`
- `os_terminal_secure_keyboard_enable`
- `os_unpaired_boot_disable`
- `os_untrusted_tls_disable`
- `os_update_OTAPKI_allow`
- `os_update_auto_RSR_allow`
- `os_update_enforced_software_update_delay`
- `os_video_conferencing_remote_control_disable`
- `os_world_writable_library_folder_configure`
- `os_world_writable_system_folder_configure`
- `system_settings_install_macos_updates_enforce`
- `system_settings_location_services_enable`
- `system_settings_location_services_menu_enforce`
- `system_settings_loginwindow_loginwindowtext_enable`
- `system_settings_software_update_app_update_enforce`
- `system_settings_software_update_download_enforce`
- `system_settings_time_machine_auto_backup_enable`
- `system_settings_time_machine_encrypted_configure`
- `system_settings_wake_network_access_disable`

</details>

A matching rule supports a control; it does not by itself establish CNSSI-1253 compliance.
