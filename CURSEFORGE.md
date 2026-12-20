# Suppression Recruitment

**Scan zones and manage player conversations, with you in control of every message.**

Suppression Recruitment runs `/who` scans in zones you choose and keeps a contact list with a conversation history for each person. You can send a whisper or, at a mailbox, a mail. Suppression Recruitment never sends anything on its own.

## Features

- **Zone scans**, run one `/who` slice at a time across the zones you tick. Add a zone while standing in it.
- **Contact pipeline**, move people through Queued, Contacted, Replied, Recruited and Archived as conversations progress.
- **Message history**, keep a full history for each person, with timestamps.
- **Whispers you approve**, send one at a time with a click. With One-click send off, load the message into chat and press Enter.
- **Mail at a mailbox**, use separate subject and body templates to mail the next queued person or a selected contact.
- **Message templates**, use `{name}` and `{level}` in whisper and mail text.
- **Scan controls**, set a level range and slice size, and see scan progress.
- **Settings**, manage whispers, mail, scans, zones and data in Zip settings.

## Commands

`/beg` and `/begbuddy` remain available as legacy aliases for `/sr`.

| Command | Effect |
|---|---|
| `/sr` | Open or close Suppression Recruitment |
| `/sr scan` | Run the next `/who` slice |
| `/sr addzone` | Add and tick the zone you are standing in |
| `/sr nextzone` | Move to the next ticked zone |
| `/sr mail` | At an open mailbox, mail the top person in Queued |
| `/sr reset` | Restart the slice plan for the zone being scanned |
| `/sr settings` | Open settings |
| `/sr probe` | Print which APIs exist on your client |
| `/sr pause` | Stop sending |
| `/sr resume` | Allow sending |
| `/sr save` | Ask the client to write SavedVariables |
| `/sr template` | Reset the message to the default |
| `/sr template <text>` | Set the message directly |
| `/sr dumpwho` | Dump raw Who fields for entry 1 |
| `/sr export` | Show every contact in a copyable window |
| `/sr clear` | Move everyone in Queued to Archived |
| `/sr wipe confirm` | Delete all data |

## Part of the Zip addons

Suppression Recruitment is one of the Zip addons. Open its settings at Esc > Options > AddOns > Zip. Each Zip addon has its own tab, with pages, Profiles and shared Window controls for locking, sizing and resetting position. Suppression Recruitment works on its own; it does not need another Zip addon.

Use `/sr open`, `/sr settings`, `/sr lock`, `/sr unlock`, `/sr reset`, `/sr scale`, `/sr minimap`, `/sr profile`, `/sr list` or `/sr help` for shared Zip commands (legacy `/beg` works as an alias). The Zip minimap button opens an addon with a left click, opens settings with a right click, and can be dragged to move. Use `minimap` to hide or show it.

Profiles save Suppression Recruitment settings under a name, load them on any character, or reset them to defaults. Profiles do not change records, history or contacts. Shared settings words are machine translated into German, French, Spanish, Russian, Portuguese, Italian, Korean and Chinese. Addon text is English.

Suppression Recruitment is for WoW Classic Era, Hardcore and WoW Forever. It uses no libraries.
