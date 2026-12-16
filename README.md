# rsNomadNet

An experimental local web client compatible with NomadNet, built on the
sibling `rsReticulum`, `rsLXMF`, `rsRRC`, and `rsRRC-client` projects.

The current development slice provides:

- a single local Rust process with an embedded web interface;
- persistent application state in SQLite;
- a Reticulum runtime adapter and read-only interface statistics;
- an announced `lxmf.delivery` destination accepting packet and Resource
  deliveries;
- a persistent editable LXMF announce name and manual `Announce Now` control
  in the local-identity dialog;
- signature verification against identities recalled by rsReticulum;
- persistent outbound LXMF queue with automatic, opportunistic, Direct, and
  propagated delivery;
- proof-backed opportunistic and Direct delivery, including automatic
  opportunistic-to-Direct fallback when a message exceeds the packet MTU;
- exponential delivery retries, visible delivery states, terminal failure
  reporting, and recovery of sends interrupted by an application restart;
- automatic selection of the closest active propagation node, optional
  per-message node override, stamped propagation deposits, and periodic
  store-and-forward downloads;
- inbound deduplication across opportunistic, Direct, Resource, and propagated
  delivery paths;
- persistent conversations with durable unread counts and per-peer drafts, a
  compact navigation tree, quick replies, and a full web message composer for
  new peers;
- conversation search, guarded local-history deletion, compact delivery
  status, and optional technical details for message hashes, signatures,
  timestamps, attempts, propagation nodes, and errors;
- live and cached announce discovery for `lxmf.delivery`,
  `nomadnetwork.node`, `lxmf.propagation`, and `rrc.hub`;
- a persistent directory of peers, remote NomadNet nodes, propagation nodes,
  and RRC hubs;
- remote `/page/` requests over Reticulum Link, including Resource responses;
- a 1 MiB page limit plus bounded line count and line length before Micron AST
  construction;
- a safe Micron-to-AST renderer with nested sections, alignment, inline
  formatting and colours, page links, `lxmf@` message links and anchors,
  styled dividers, preformatted blocks, page colours, table sizing, and cache
  headers;
- inspectable/clearable page cache, browser history, cancellable navigation,
  retryable error views, reload, and persistent node-named page bookmarks in
  the navigation tree;
- remote `/file/` downloads with single- and multi-segment Resource support,
  Python NomadNet filename metadata, safe filenames, common MIME types, and a
  pre-allocation 64 MiB client-side limit;
- Micron table rendering with table/column alignment and sizing on a
  fixed-width font grid;
- Micron text/password inputs, checkbox and radio controls;
- compatible form submission using `field_*` and `var_*` MessagePack request
  keys, including submit-all and fixed link variables;
- isolated asynchronous Micron partials with field forwarding, independent
  page requests, bounded refresh intervals, and timer cancellation on
  navigation;
- an rsRRCD-compatible RRC v1 CBOR codec for HELLO/WELCOME, room lifecycle,
  messages, actions, notices, PING/PONG, errors, and Resource envelopes;
- a multi-hub RRC session manager with Link identification, HELLO/WELCOME,
  JOIN/PART, MSG/ACTION, Resource transfer, incoming events, automatic PONG,
  reconnect backoff, and room restoration;
- persistent RRC hub profiles and message history; room keys intentionally
  remain session-only, matching NomadNet;
- RRC connect, disconnect, room lifecycle, history API and a compact web chat
  interface with hubs in the navigation tree and per-room drafts;
- typed RRC public-room and room-member discovery via LIST/WHO;
- coalesced RRC LIST, per-room WHO, and PING requests with visible loading,
  empty-result, failure, and timeout states;
- live structured RRC room topics, registration state, and modes with
  backwards-compatible fallback for hubs that do not advertise them;
- dependency-free RRC UI regression tests for delayed room replies, multi-hub
  unread isolation, room selection, and hub removal;
- automatic SQLite schema reconciliation through version 7, with startup
  rejection of databases created by newer incompatible versions;
- bounded retention for per-peer message history, browser cache entries and
  bytes, known announces, RRC history, and operational errors;
- tracked and cancelled browser, delivery, and RRC query tasks, with interrupted
  outbound messages recovered from the persistent queue after restart;
- repeatable fault-injection and live interoperability harnesses covering
  rsReticulum, rsLXMF, rsRRCD, Python NomadNet RRC, and Python LXMF;
- optional Bearer authentication, same-origin mutation checks, bounded HTTP
  request bodies, and restrictive browser security headers;
- explicit module boundaries for LXMF conversations, remote-page browsing,
  and RRC;
- a versioned HTTP API and WebSocket event stream.

## Frontend architecture

The Reticulum, LXMF, RRC, persistence, and Micron parsing code is exposed by
the `rsnomadnet_core` library. Frontends use `service::AppService` for
application operations and subscribe to typed `ServerEvent` updates instead of
accessing SQLite or runtime command channels directly.

The existing web frontend is an adapter built with the `web` Cargo feature and
the `nomadnet-rs` binary in `src/bin/web.rs`. The core can be checked without
the HTTP stack, which is the supported foundation for an additional terminal
frontend:

```text
cargo check --no-default-features --features reticulum-client --lib
```

The terminal frontend uses `tvision-rs` and provides live network information,
LXMF conversations, a destination directory, RRC hub windows, and a Micron page
browser. It runs
the synchronous terminal event loop on the main thread while Reticulum remains
on the Tokio worker runtime:

```text
cargo run --features tui --bin nomadnet-tui -- --offline
```

Select a peer in LXMF Conversations or Directory, then press `Enter`.
The chat list shows the contact name, or the announced peer name when no contact
name is set, falling back to the hex address. New announces update these names
without changing the selected chat.
This opens one conversation window containing scrollable message history and
the new-message field; the selected peer is shown in its title. The window uses
the blue palette, with a native splitter separating the resizable history pane
from the fixed one-line composer. Press `Enter` in the composer to send without
closing the window; `Tab` switches between the panes. `Ctrl-L` deletes the current
peer's history from the local database, without closing the window or clearing
the current input. Messages awaiting delivery prevent deletion. The shortcut
is shown in the status line while the chat is active. Use `Alt-X` to
leave the terminal frontend. Enter on an RRC hub or NomadNet node in Directory
opens the corresponding hub or page-browser window.
RRC uses a blue split-pane window: connected servers on the left, Disconnect and
Rooms buttons below them, and a horizontal radio-button strip on a gray background, room history with
a scrollbar, and message input on the right. Rooms requests the server's room
list; selecting a room sends Join only if it has not already been joined.
Joined rooms switch locally. The current confirmed room is marked. Inactive
rooms show new-message counts as `room (3)`; opening the room clears its count.
These counts are kept for the lifetime of the window. Use Tab/Shift-Tab to move between controls
and reach room buttons outside the visible strip. Enter in the input sends text
to the selected room. Supported commands: `/join room [key]`, `/part [room]`,
`/register [room]`, `/nick name`, `/rooms`, `/users [room]`, `/ping`, `/disconnect`, and `/me text`.
`/register` uses the selected room when no name is provided; server permissions
still apply. Sending the registration request does not imply server approval.
Requests run asynchronously; failures retain the draft. Drafts are separate per
server and room for the lifetime of the window. Closing the window does not
disconnect the servers; use Disconnect explicitly.
Only one RRC window is opened: choosing another RRC server in Directory connects
it and selects it in the existing window. Legacy layouts with several RRC windows
restore a single window. `Ctrl-L` clears the locally stored history of the selected
room on the selected server, including that server's shared messages without a
room. Messages assigned to other rooms, other servers, and the input draft are unchanged.
The shortcut is shown in the status line while RRC is active.
History rows contain only `sender: message`. Sender names longer than 15
characters are shortened to the first eight and last four, separated by `...`.
Command status occupies one line below the left-hand buttons, without a separate
panel or room label. Messages from the hub itself show only their body.
The room strip is one row high. Successful Disconnect clears its room names and
the visible message history without deleting stored messages.
Enter on an offline server reconnects it; reopening its existing window from
Directory also reconnects. JOIN waits for the hub's joined-room confirmation
(up to 30 seconds) before selecting the room and clearing the input.
In a chat, `Ctrl-A` opens the file chooser and immediately sends the selected
file using direct LXMF delivery, compatible with NomadNet file attachments.
Files are read from their original paths into memory: there is no persistent
file outbox, automatic retry, or restart recovery. Text drafts are unaffected.
After an incoming attachment has arrived over the network, a non-modal window
shows its filename, byte size and sender verification status. Accept saves it
directly to `~/.rsNomadNet/files` (or `files` inside `--state-dir`); Decline or
closing the offer discards it without writing to disk. Filename collisions
produce a new name rather than overwriting existing files. Transport delivery
confirmation is separate from the recipient's local save/decline decision.
The safety limits are 16 MiB per file, 32 pending files and 64 MiB total pending
data. Unanswered offers expire after 10 minutes and are lost on exit. File bytes
are never stored in the database; only the normal chat record is retained.
Reopening a target focuses its existing window. LXMF drafts remain in the input
until the core confirms that the message was saved; failed sends keep the text
and show an error in the conversation. In history, `PageUp` at the first row
loads 500 older messages (up to 10,000 per open conversation). Directory shows
the 200 most recent destinations and retains the selected entry during refresh.
Directory has independent Peer (`Alt-P`), Propagation (`Alt-O`), RRC (`Alt-R`),
and Node (`Alt-N`) checkboxes, all enabled initially. These shortcuts apply while
Directory is active; the checkboxes also support mouse clicks and focused `Space`.
The filters occupy a fixed one-line pane above the list, separated by a native
TVision splitter joined to the window frame; the list pane grows with the window.
The list has a vertical scrollbar. The mouse wheel scrolls the active Directory
by three entries per step, including when focus was on its filter checkboxes.
Filtering preserves the selected destination if it remains visible. Filters apply
to the loaded 200 entries. Their state is saved on normal exit in `tui.yaml`
under `directory_filters` (`peer`, `propagation`, `rrc`, `node`) and restored on
startup, even if Directory was closed at exit. Closing and reopening Directory
also preserves the filters. Older layouts without these settings enable all four.
Omit `--offline` to start the configured Reticulum interfaces.

The Windows menu (`Alt-W`) opens Conversations, Network, and Directory. Selecting
an already open window focuses it without creating another copy; a closed window
can be reopened here, including after restoring a saved layout.
The same menu provides Size/Move (`Ctrl-F5`), Zoom (`F5`),
Tile, Cascade, Next (`F6`), Previous (`Shift-F6`), and Close (`Alt-F3`).
In Size/Move mode use arrows to move, Shift-arrows to resize, Enter to accept,
or Escape to cancel. Network is a gray information window without scrolling.
Interface RX/TX counters use KB (1024 bytes) with two decimal places. Their columns
align at the right edge and follow window resizing; long interface names are clipped.
In Network, `Ctrl-N` edits the LXMF announce name. Confirming with OK saves it in
the shared identity settings and sends an announce; Cancel leaves it unchanged.
`F9` sends an announce with the saved name from any window. Both shortcuts appear
in the relevant status lines. Network displays the result, including offline errors;
an edited name is still saved when offline and used at the next network startup.

On normal exit (`Alt-X`), the TUI saves open windows, their positions and sizes,
the active window, and each Browser's current address to `~/.rsNomadNet/tui.yaml`.
With `--state-dir`, the file is stored in that directory alongside `nomadnet.db`
and the identity; `--rns-config` does not change this location. The next launch
restores the saved layout, including LXMF conversations and RRC hubs. Closed
windows stay closed. Coordinates and sizes are adjusted to fit a smaller terminal.
Restored Browser and RRC windows wait until the network is online before loading.
Page form contents and navigation history are not stored in `tui.yaml`.

The layout is written atomically and is owner-only on Unix. If the file is
invalid or has an unsupported version, the default windows are used and the
original file is not overwritten; a diagnostic is printed after exiting.
To reset the layout, rename `tui.yaml` while the TUI is not running. Forced
termination or a crash does not save the latest layout.

The page browser has a gray window frame and a black page background by
default (Micron page colors override the default). It renders headings,
sections, inline colors and emphasis, aligned/wrapped text, literal blocks,
tables, anchors, links, forms, and refreshing partials. Resizing reflows the
page without clearing edited fields. Each browser has independent navigation
history and cancels pending requests when navigating away or closing.
Use `Tab` / `Shift-Tab` to select links and form controls, `Enter` to follow a
link, and `Space` to toggle checkboxes/radio buttons. Links and controls also
respond to mouse clicks. `Up` / `Down`, `PageUp` / `PageDown`, and the mouse wheel
scroll the page; `Home` / `End` jump to the beginning/end.

| Browser key | Action |
| --- | --- |
| `Left` / `Right` | Back / forward in this window's navigation history |
| `Ctrl-R` | Reload the current page and resume automatic partial updates |
| `Esc` | Stop loading and automatic partial updates; keep the window open |
| `Ctrl-L` | Focus the address field; `Enter` opens the entered address |
| `Shift-Left` / `Shift-Right` | Scroll wide literal blocks and tables horizontally |
| `Alt-F3` | Close the window and cancel its pending requests |

In input fields, unmodified left/right arrows move the text cursor.
Browser shortcuts appear in the application status line while its window is active;
there is no button toolbar.
LXMF links open a conversation. File downloads still require the web frontend.

To build the terminal frontend for an already running `rnsd-rs` shared instance:

```text
cargo build --no-default-features --features=reticulum-client,tui --bin nomadnet-tui
./target/debug/nomadnet-tui
```

For network diagnostics, start the TUI with `--log-file /tmp/nomadnet-tui.log`.
Choose a new filename each time: existing files (including symlinks) are refused,
not overwritten. On Unix the log is created with owner-only permissions.
Logs go to the file, never to the TUI terminal. The default filter includes Link
and Resource diagnostics; `RUST_LOG` overrides it. Logs may contain peer/link
identifiers, so review them before sharing. Logging is disabled by default;
diagnostic files are not rotated and should only be enabled while reproducing
an issue.

The browser interface deliberately omits QR codes, BLE management, page
hosting, and printing. Reticulum interfaces are exposed only as read-only
statistics. The intended scope is LXMF text messaging, remote NomadNet page
browsing, and RRC.

## Sibling projects

| Project | Role |
| --- | --- |
| `rsReticulum` 1.6.2 | Reticulum runtime, identities, paths, Links, packets, Resources, and interface statistics. |
| `rsLXMF` 1.3.2 | LXMF message format, delivery identities, propagation deposits, and store-and-forward retrieval. |
| `rsRRC` | Shared RRC v1 CBOR protocol and optional structured extensions. |
| `rsRRC-client` | Reusable multi-hub RRC client, reconnect logic, discovery, and administration helpers. |
| `rsRRCD` | Compatible Rust RRC hub used for interoperability and live testing. |

## Run

```text
cargo run -- --offline
```

Then open `http://127.0.0.1:8080`.

For Web UI development, `build.rs` tracks the embedded files in `web/`.
Use `cargo-watch` to rebuild and restart the server automatically whenever
Rust or Web sources change:

```text
cargo watch -w src -w web -w Cargo.toml -w build.rs -x 'run -- --offline'
```

To start the adjacent rsReticulum runtime, omit `--offline` and optionally
provide its configuration directory:

```text
cargo run -- --rns-config ~/.rsReticulum
```

On first startup, Reticulum computes a destination stamp for `lxmf.delivery`.
It reuses the result from `storage/stamps/` in the Reticulum configuration
directory. Both frontends limit the advertised name to 128 characters and
shorten it at a UTF-8 character boundary if its encoded LXMF data exceeds
the 299-byte announce budget.

Outgoing messages and attachments use the recipient’s advertised delivery
stamp cost. The client allows 90 seconds to calculate this stamp. Propagated
messages also carry a separate stamp for the propagation node. Both costs
retain the fractional precision advertised by LXMF 1.3.2.

Application state defaults to `~/.rsNomadNet`. Override it with
`--state-dir`.

The HTTP listener is intentionally loopback-only by default.

## Remote access and security

Non-loopback binding requires both explicit permission and a Bearer token:

```text
umask 077
openssl rand -hex 32 > ~/.rsNomadNet/web-token
cargo run --release -- \
  --listen 0.0.0.0:8080 \
  --allow-remote \
  --auth-token-file ~/.rsNomadNet/web-token
```

Open the page and enter the token when prompted, or use a one-time fragment
such as `https://nomad.example/#access_token=<token>`. The fragment is removed
from the address bar and the token remains in that tab's `sessionStorage`.
API clients must send `Authorization: Bearer <token>`.

Bearer headers are not ambient browser credentials, so cross-site pages cannot
silently authenticate. State-changing API calls additionally reject
cross-origin browser requests. CSP, `frame-ancestors`, no-referrer, MIME
sniffing protection, and a 2 MiB HTTP request-body limit are applied globally.

The built-in server does not terminate TLS. Remote access must be placed behind
an HTTPS reverse proxy that preserves the original `Host` header. Do not expose
plain HTTP over an untrusted network: the token and message contents would be
visible in transit.

The state directory is restricted to mode `0700` on Unix. The Reticulum
identity and SQLite database are restricted to `0600`. RRC room keys are
session-only; upgrading to schema v7 clears keys persisted by older builds.
SQLite still contains message history, drafts, addresses, and settings in
plaintext, so the state directory and backups must be treated as sensitive.

## Reliability tests

The deterministic fault matrix exercises Link recovery, Resource retry and
proof handling, duplicate and corrupt LXMF input, propagation-node changes,
database migration, and restart recovery:

```text
tests/reliability_matrix.sh
```

The live harness uses the sibling Rust projects and the editable Python
Reticulum, LXMF, and NomadNet packages installed in `.venv`. Set `PYTHON`
to an alternative interpreter path if needed. The `lxmf` scenario only
requires the Python Reticulum and LXMF packages.

```text
tests/live_interop.sh ~/.rsReticulum preflight
tests/live_interop.sh ~/.rsReticulum rrc
tests/live_interop.sh ~/.rsReticulum lxmf
tests/live_interop.sh ~/.rsReticulum all
```

The RRC scenario covers WELCOME, LIST, JOIN, WHO, PING, and message exchange
between Python NomadNet RRC and rsRRCD. The LXMF scenario sends messages from
both lxmd-rs and Python LXMF into rsNomadNet and verifies discovery of a fresh
rsLXMF propagation node. To include a live Python NomadNet page fetch, set
`PYTHON_NOMADNET_DESTINATION` to its 32-character destination hash; set
`REQUIRE_PYTHON_NOMADNET=1` to make that optional peer mandatory.

## Production build and installation

Run the complete release gate:

```text
scripts/verify-release.sh
```

It runs locked Rust tests, strict Clippy, Web UI tests, and a stripped
release build. Install the binary and hardened systemd unit with:

```text
sudo scripts/install.sh
sudo systemctl enable --now rsnomadnet.service
```

`PREFIX` and `DESTDIR` are supported for staged installations. The supplied
unit uses a dynamic user, a private `/var/lib/rsnomadnet` state directory,
loopback-only HTTP, `/etc/reticulum`, a restrictive umask, and systemd
sandboxing. Review the unit before enabling it if the Reticulum configuration
or installation prefix differs.

The stable packaging target for now is the release binary plus the systemd
unit. Distribution-specific DEB, RPM, container, and desktop packages are
deferred until deployment feedback establishes which targets are useful.

## Backup and upgrade

Create a consistent online SQLite backup together with the local identity:

```text
scripts/backup.sh ~/.rsNomadNet ~/backups/rsnomadnet-$(date +%F).tar.gz
```

The archive is mode `0600` and must be protected like the live identity.
To restore, stop rsNomadNet, extract the archive into an empty state directory,
verify ownership and modes (`0700` directory, `0600` files), and start the same
or a newer binary.

Before an upgrade:

1. Run `scripts/verify-release.sh`.
2. Create and verify a backup archive.
3. Stop the service, replace the binary, and start it again.
4. Check `/api/v1/health`, the Network view, one LXMF conversation, and any
   configured RRC hubs.

Schema upgrades are automatic and reject newer unknown schemas. Downgrading
across a schema migration is unsupported; restore the pre-upgrade backup
instead.

## Status

This repository is an experimental but usable vertical slice. Runtime
lifecycle, interface statistics, directory discovery, persistent LXMF
messaging, automatic/direct/opportunistic/propagated delivery, multi-hub RRC,
and remote-page browsing are functional and have interoperability coverage.
The web browser supports the practical Micron Guide surface, forms, partials,
anchors, cache control, Resource responses, and downloads. Messaging includes
durable unread state and drafts, searchable history, delivery details, and
responsive navigation. Browser, messaging, RRC, reliability, security, and
deployment-hardening blocks are complete.
The TUI browser renders the shared Micron model with interactive forms, links,
anchors, and partials; file downloads remain web-only. Its keyboard controls and
shared-instance build command are documented above.
