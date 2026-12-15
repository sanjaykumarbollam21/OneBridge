# OneBridge Skills Reference

This document catalogues all built-in OneBridge skills across Phases 2–8 and Phase B updates, including parameters, confirmation tiers, target platforms, and English / Hinglish / Tenglish example phrases.

---

## Confirmation Tiers

| Tier | Behavior |
|---|---|
| `none` | Executes immediately without prompting. |
| `soft` | Displays a 3-second countdown banner with `[Undo]` / voice `"cancel"`. Auto-executes if not cancelled. |
| `hard` | Requires explicit verbal (`"yes"`) or UI tap confirmation before execution (30s timeout). |

---

## Skill Catalogue

### System & Device Control

| Skill | Platforms | Default Target | Confirmation | Parameters | Examples (EN / Hinglish) |
|---|---|---|---|---|---|
| `lock_device` | `windows`, `android` | `pc` | `hard` | `force?: bool`, `message?: str` | `"lock my pc"` / `"pc lock karo"` |
| `set_volume` | `windows`, `android` | `self` | `none` | `level: int (0-100)` | `"set volume to 65"` / `"volume 50 karo"` |
| `open_app` | `windows`, `android` | `self` | `none` | `app_name: str` | `"open Spotify"` / `"launch VS Code on laptop"` / `"kholo WhatsApp"` |
| `toggle_flashlight` | `android` | `phone` | `none` | `state: on\|off\|toggle` | `"turn on flashlight"` / `"torch jalao"` |
| `toggle_dnd` | `android`, `windows` | `phone` | `none` | `state: on\|off\|toggle` | `"turn on do not disturb"` / `"dnd band karo"` |
| `quick_settings` | `android`, `windows` | `phone` | `none` | `setting`, `state?`, `value?` | `"turn on wifi"` / `"set brightness to 75"` |
| `media_control` | `windows`, `android` | `self` | `none` | `command: play\|pause\|toggle\|next\|previous\|stop\|mute\|unmute` | `"pause music"` / `"agla gaana"` |
| `get_battery` | `android` | `phone` | `none` | *(none)* | `"phone battery"` / `"phone battery entha"` / `"phone ki battery kitni hai"` |
| `pc_file_and_system` | `windows` | `pc` | `none` (`hard` for `shutdown`/`restart`/`sleep` or executable/archive `open_file`) | `operation` (`screenshot`, `shutdown`, `restart`, `sleep`, `open_folder`, `open_file`, `disk_usage`, `battery_status`, `list_processes`, `show_desktop`, `minimize_window`, `maximize_window`, `snap_left`, `snap_right`, `sleep_display`), `path?` | `"take a screenshot"` / `"open resume.pdf on my pc"` / `"show desktop"` / `"snap window left"` |

### Calls, SMS, Messaging & Notifications

| Skill | Platforms | Default Target | Confirmation | Parameters | Examples (EN / Hinglish) |
|---|---|---|---|---|---|
| `make_call` | `android` | `phone` | `hard` | `recipient: str`, `number?: str` | `"call Mom"` / `"Mom ko call karo"` |
| `answer_call` | `android` | `phone` | `soft` | `call_id?: str` | `"answer the call"` / `"call uthao"` |
| `reject_call` | `android` | `phone` | `none` | `call_id?: str` | `"reject the call"` / `"call kaat do"` |
| `send_sms` | `android` | `phone` | `hard` (new) / `soft` (repeat in session) | `recipient`, `text`, `number?`, `recipient_label?` | `"text Mom saying I am home"` / `"Mom ko sms bhejo I am home"` |
| `send_whatsapp` | `android` | `phone` | `hard` | `recipient: str`, `message: str` | `"please send whatsapp to Alice Smith saying on my way"` / `"Ravi Kumar ko whatsapp pe hello bhejo"` |
| `send_message` | `android` | `phone` | `hard` | `recipient`, `message`, `app?` | `"send a message to Bob saying Running late"` |
| `read_notifications` | `windows`, `android` | `self` | `none` | `app_name?`, `limit?` | `"read my notifications"` / `"mere notifications padho"` |
| `reply_to_notification` | `android` | `phone` | `soft` | `reply_text`, `notification_id?`, `app_name?` | `"reply to notification saying okay"` |
| `dismiss_notification` | `android` | `phone` | `none` | `notification_id?`, `app_name?` | `"dismiss the notification"` |
| `clear_notifications` | `android` | `phone` | `none` | *(none)* | `"clear all notifications"` / `"sab notifications hatao"` |

### Productivity, Alarms, Timers & Navigation

| Skill | Platforms | Default Target | Confirmation | Parameters | Examples (EN / Hinglish) |
|---|---|---|---|---|---|
| `set_alarm` | `android` | `phone` | `none` | `time: str`, `label?: str` | `"set an alarm for 6 am"` / `"6 baje ka alarm lagao"` |
| `set_reminder` | `windows`, `android` | `self` | `none` | `title: str`, `time?: str` | `"remind me to buy milk at 5 pm"` |
| `set_timer` | `windows`, `android` | `self` | `none` | `duration: str`, `label?: str` | `"set a timer for 5 minutes"` / `"10 minutes ka timer lagao"` |
| `add_calendar_event` | `android`, `windows` | `phone` | `soft` | `title`, `start_time`, `end_time?`, `location?` | `"add calendar event Design Review at 4 pm"` |
| `navigate_to` | `android` | `phone` | `none` | `destination`, `mode?` | `"navigate to Bangalore Airport"` / `"Airport ka rasta dikhao"` |
| `web_search` | `windows`, `android` | `self` | `none` | `query: str`, `engine?` | `"search on youtube for lofi beats on pc"` / `"youtube search FastAPI"` |
| `open_website` | `windows`, `android` | `self` | `none` | `url: str` (`http`/`https` only) | `"open github.com on my pc"` / `"visit website https://docs.python.org/3/"` |

### Files, Clipboard, Handover & Personalization

| Skill | Platforms | Default Target | Confirmation | Parameters | Examples (EN / Hinglish) |
|---|---|---|---|---|---|
| `find_file` | `windows`, `android` | `self` | `none` | `query: str`, `device?: str` | `"find file resume.pdf"` / `"resume file khojo"` |
| `send_file` | `windows`, `android` | `self` | `soft` (`hard` for executables/archives) | `query`, `from_device?`, `to_device?` | `"send report.pdf to my phone"` |
| `copy_to_device` | `windows`, `android` | `self` | `none` | `text`, `target_device?` | `"copy this to my laptop"` |
| `paste_from_device` | `windows`, `android` | `self` | `none` | `source_device?` | `"paste from phone"` |
| `continue_on_device` | `windows`, `android` | `pc` | `none` | `target_device?`, `context_type?` | `"continue this on my pc"` |
| `remember` | `windows`, `android` | `self` | `none` | `text: str` | `"remember my locker code is 1234"` |
| `recall` | `windows`, `android` | `self` | `none` | `query: str` | `"recall locker code"` |
| `forget` | `windows`, `android` | `self` | `none` (`hard` for `"everything"`/`"all"`) | `query: str` | `"forget locker code"` |
| `list_preferences` | `windows`, `android` | `self` | `none` | *(none)* | `"list my preferences"` |
| `create_routine` | `windows`, `android` | `self` | `soft` | `name: str`, `steps: list` | *(API / voice)* |
| `run_routine` | `windows`, `android` | `self` | `none` | `name: str` | `"run routine work mode"` |
| `delete_routine` | `windows`, `android` | `self` | `soft` | `name: str` | *(API / voice)* |

---

## Platform Limits & Privacy Safeguards

- **SMS Safety**: Maximum **5 SMS/hour** and **20 SMS/day** per user. Short codes (`< 7` digits) and premium prefixes (`1860`, `1800`, `140`, `141`, `1900`, `1909`, `*`, `#`) are blocked. Phone numbers are normalized to E.164 (`+91` default) and always masked to the last 4 digits (`••••• 4321`) in voice prompts, UI, and logs.
- **Notification Filtering**: Default-deny per-user package allowlist. Banking/authenticator packages and OTP messages are dropped automatically and never stored on disk.
- **Data Isolation**: All personalization facts, preferences, and routines are strictly scoped per `user_id` and never logged.
