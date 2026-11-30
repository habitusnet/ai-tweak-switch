# Routing control (R3) and two more local servers (design, 29 Nov 2026)

Status: **built on branch `feat/0.8-routing-control` for 0.8.0**, under the owner's decision of 29 Nov 2026 (DECISIONS.md, items 7 and 8). Extends `2026-11-21-local-inference-routing-design.md` (R1 observation, R2 guidance). Not yet checked on the owner's Mac; the open gates below stay open until it is.

## Part A: LM Studio and `mlx_lm.server`

Both join `localServers` in `Resources/Harnesses.json` with `"documentationOnly": true`. Every place that names them says "from documentation, not yet checked on this Mac". Recognition is unchanged in kind: libproc socket state of processes with an exact executable name, plus the catalogued default port. No request is sent to any server and no process arguments or environment are read.

| Server | Process name | Default port | API | Source (cited, not re-fetched in this build run) |
| --- | --- | --- | --- | --- |
| LM Studio | `LM Studio` (the app's executable) | 1234 | OpenAI-compatible `/v1`; Anthropic-compatible `/v1/messages` | lmstudio.ai/docs/developer/core/server, lmstudio.ai/docs/cli/server-start, lmstudio.ai/docs/developer/openai-compat, lmstudio.ai/docs/developer/anthropic-compat; models in `~/.lmstudio/models` (lmstudio.ai/docs/app/advanced/import-model) |
| `mlx_lm.server` | none (runs inside Python) | 8080 | OpenAI-compatible chat API only | github.com/ml-explore/mlx-lm/blob/main/mlx_lm/SERVER.md |

- `mlx_lm.server` is a Python program, so its executable name is the interpreter's. Matching it would need the process arguments, which AI Switch never reads. It is catalogued with no process names: it is never listed as listening, and a route at loopback port 8080 reads "Local, unrecognized" with the hint that 8080 is `mlx_lm.server`'s documented default. A server with no process names never produces "(not running)", because nothing could prove it isn't.
- For a documentation-only server, a route at its default port with nothing seen listening reads "*name*'s documented port, not seen listening", not "*name* (not running)": the process name is not confirmed, so absence of a match proves little.
- `~/.lmstudio/models` is recorded as the documented location only. It is not read: LM Studio has no cloud-forwarding equivalent of Ollama's `remote_host`, so there is nothing to report from it.
- Each server lists the APIs its documentation names (`apis`), and each route setting names the API its harness speaks (`api`, `anthropic` for Claude Code). Routing control offers only servers whose APIs include the harness's.

## Part B: routing control (R3, option B)

For a harness whose **user-scope** route setting is catalogued with an `api` (today only Claude Code: `env.ANTHROPIC_BASE_URL` in `~/.claude/settings.json`), the per-tool summary in Harnesses offers **Use Local Server…** and, while AI Switch's change is recorded, **Restore Original**.

Use Local Server, in order:
1. Offered only for a recognized server **observed listening** on loopback or all interfaces, with a matching API. The target is `http://<address>:<observed port>` for the loopback address the server takes: `127.0.0.1` when an IPv4 listener takes it (bound there or to all interfaces), else the lowest other 127.x address it is bound to, else `[::1]` for an IPv6-only listener (issue #44). The fresh check before writing looks for a listener that still takes that address, not just the port. Refused while a managed-settings reading sets the endpoint (managed settings take precedence, so a user value would not apply), while another change to the same file is still recorded, and whenever `canAct` is false.
2. Off the main actor: re-scan sockets (the target must still be listening), then read the file and its one key.
3. `OperationRecord` (`capability: "harness.route"`) with a `RouteEditRecord` (harness id, display path, key path, original value or absence, written value, which container AI Switch would create) goes through `JournalService` **before** any write.
4. Write: re-read and require the key and layout to match what was recorded; edit the bytes of that one member only; parse the result and require it to equal the original document with only that key changed; write a temporary sibling with the original file's permissions and flush and close it (RouteEdit's own replace, the same steps as `DurableFile` with the check moved later); then, just before the rename, re-read the original and require it unchanged (same inode, same bytes); rename and flush the folder. The check comes after the flush because `F_FULLFSYNC` can take a noticeable time, and a save Claude Code makes during it would otherwise be overwritten. A window remains, the check's own read plus the rename: a save that lands in it is lost. Nothing closes it without a lock both programs honour, and Claude Code has none that AI Switch knows of (eng review 2026-11-29, R1/D19). A refusal before the rename finishes the record **Failed, no change made**.
5. Read back: the key must equal the written value and the whole document must equal the expected one. Then the record finishes **Applied**; a mismatch after the rename finishes it **Needs review**.

Restore Original applies `RouteRestoration.evaluate(original:applied:current:)`: current equals the original → already restored; current equals what AI Switch wrote → write the original back (or remove the key, and any `env` object AI Switch created if it is still otherwise empty) through the same write path; anything else, or an unreadable file → **Conflict, nothing changed**. "Keep Current; Dismiss Recovery" finishes the record Completed without touching the file. Route records survive relaunch like Siri records (`JournalService.open` does not fail them). Restore gives back the same value, not always the same bytes: the record keeps only origins, so JSON escapes or whitespace inside the edited member may be normalised (an original written `https:\/\/host` comes back as `https://host`). Every other byte of the file is unchanged (eng review R11).

### Safety boundaries

- One key in one user file. Never the managed file, a project file, a shell profile, or any other key.
- Refused: a missing file (AI Switch doesn't create one), a symbolic link (file or its folder), a file not owned by the user, a file with other hard links, a file over 1 MiB, invalid JSON, a non-object root or `env`, duplicate keys on the path, a current value that isn't absent or exactly `scheme://host[:port]` (a path, query, user info or other text could not be recorded without keeping more than the origin).
- Preserved: every other byte of the file in the replace case; on insert, the new member is placed before the first existing member with that member's indentation. All keys and values are proven preserved by the parse comparison. The new copy is given the old file's group and permission bits; when the group can't be set (this user isn't a member of it), the edit is refused and nothing changes (issue #45). Extended attributes and ACLs of the old file are not carried over (the file is replaced by rename).
- The file is parsed in memory only. The journal holds the display path, key path and the two origins; no other content, never a token. No message, error or export contains file content.
- AI Switch never launches the harness, never starts or serves a model, never sends a request to the server, and does not check that the harness works with it. Readback verifies the file, not the harness's behavior; running sessions may not pick up the change.

## Data kept

`operations.json`: one record per change with `routeEdit` (`harnessID`, `file`, `keyPath`, `original` or null, `applied`, `createdDepth`). The diagnostic export still carries only date, capability and state. Nothing else is stored.

## Evidence-gated (open)

1. The four LM Studio pages and `SERVER.md` were cited from the builder's knowledge; no network was used in this run. Re-read them and record the dates in `THIRD_PARTY_FACTS.md`.
2. Which LM Studio process holds the listening socket (the app, a helper, or a headless daemon) is unconfirmed; confirm on a Mac running LM Studio and adjust `processNames`.
3. LM Studio's Anthropic-compatible endpoint and whether Claude Code works against it, and against Ollama, are not verified by AI Switch.
4. Whether a running Claude Code session re-reads `settings.json` after the change is not verified; the UI says so.
5. A live end-to-end run of Use Local Server and Restore Original on the owner's Mac (with a copy of the settings file backed up first).

## Tests

`RouteEditTests` (AISwitchCoreTests), all on temporary directories: replace, insert into `env`, create `env`, remove on restore with byte-identical result, restore of a value written with JSON escapes (same value, the edited member's escapes normalised; eng review R11), nested and escaped content preserved, compact and pretty layouts, BOM, refusals (missing, symlinked file, symlinked folder, hard link, oversize, invalid JSON, non-object `env`, duplicate keys, path/query values, empty and null values, non-string value), changed-since-check, mode preserved, readback, `RouteRestoration` table, target selection (loopback and all interfaces only, API match, IPv4 vs IPv6 URL), documentation-only servers in the bundled catalogue, `mlx_lm.server` never "(not running)". `RouteControlTests` (AISwitchTests): record is journaled before the write and holds only origins; Applied after readback; Failed with no write when the file changed; restore writes back, conflict changes nothing, already-restored; dismissal; refusal while a change is pending or while managed settings set the endpoint; a relaunch keeps the record restorable.
