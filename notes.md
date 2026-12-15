# More Dragon Eggs — port notes

Ported from **More Dragon Eggs 5.0** (mod id `moredragoneggs`, `Darkere/moredragoneggs`, commit
`450678c`, Minecraft 1.21.1 NeoForge). The port targets Horizon 26.3 at the mod SDK
**`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`,
`api = "0.2"`, package format 6), re-cut as **0.2.5** on 2026-12-15 at the campaign pin
`7ec3f5b46c2cd06bff377e8080bffef3e7edff19` with the fight-only trigger (see
[Fight-only trigger (0.2.5)](#fight-only-trigger-025-2026-12-15)); before that re-cut as **0.2.1** on 2026-12-11 (see
[Recut to pin 11cd443](#recut-to-pin-11cd443-021-2026-12-11)), extended as **0.2.2** on
2026-12-11 with the restored logger (see [Logger (0.2.2)](#logger-022-2026-12-11)), as
**0.2.3** on 2026-12-11 with the warn lines for the two silent-failure paths (see
[Warn lines (0.2.3)](#warn-lines-023-2026-12-11)) and as **0.2.4** on 2026-12-11 with the
last two 0.1.0 warn lines (see [Warn lines 2 (0.2.4)](#warn-lines-2-024-2026-12-11)). The earlier pin
`0b14f8acfd97fa2c750e42795249dcc981178ca4` is retired (its assets answer 404); every 0.2.0 pin
reference below is historical. Clean-room Rust rewrite from the mod's behaviour; what the mod
does and its evidence are in [`FINDINGS.md`](FINDINGS.md).

**Licence: MIT** — the jar's own `META-INF/neoforge.mods.toml` declares `license="MIT"` and
`authors="Darkere"` (as read from `moredragoneggs-5.0.jar`, 6,389 B, sha256
`d70d9560…73d6bf`); the analysed repository commit declares `mod_license=MIT` in
`gradle.properties` and ships no LICENSE file. `precheck-mod.py` reads the same value
(`licence=MIT rank=0 (permissive)`). **The 0.1.0 note below said "all rights reserved" because the
repository has no LICENSE file; the artefact wins — the jar is the licence (ARCHITECTURE.md §8,
"the jar wins over every catalogue").** Rank 0, permissive; the port stays **local-only until the
maintainer approves publishing**. `LICENSE` (MIT) and `LICENSE-NOTICE.md` travel inside the
package.

**Format: the SDK package (2026-11-18).** This port was migrated from the retired `.hnmod`
container to the flat SDK package — see [`## Migration to the SDK format`](#migration-to-the-sdk-format).
`src/runtime.rs` is **byte-identical** to the pre-migration `mixins/moredragoneggs/runtime.rs`
(sha256 `4e4c896c720a63ea89188c04a6ced3f5a383ae8b9733c6424f7e98c5365c2f59`), including the file
inside the built package.

Status: `ported` for 0.2.5. The behaviour is complete and unit-verified (30 tests), the package
passes the registry `check` and `fits`, and **the in-game e2e has now been re-run at pin
`11cd443`** on a launcher-built game: both kill paths proven in game in both modes (see
[Recut to pin 11cd443](#recut-to-pin-11cd443-021-2026-12-11)). The no-in-game-run gap that held
0.2.0 at `ported-partial` is closed, and 0.2.2 closes the no-logger gap the same way (the
0.1.0 config/world/kill diagnostics restored through `Messages::console_log`, parsed from the
game log in every leg — see [Logger (0.2.2)](#logger-022-2026-12-11)); 0.2.3 closes the last
two silent-failure gaps from [Gaps](#gaps) (a refused `set_block` and a failed counter write
now warn at WARN level — see [Warn lines (0.2.3)](#warn-lines-023-2026-12-11)); 0.2.4 closes
the last two 0.1.0 warns (a missing podium floor and a head search with no air cell — see
[Warn lines 2 (0.2.4)](#warn-lines-2-024-2026-12-11)). The
0.1.0 in-game run at the bottom is historical evidence for the behaviour at its old pin.

## Approach (from the pin's `docs/modpacks.md`)

- **Class `content`, tier `logic`**, core, P2 (`ports/_shared/source-map/atm10-sources.csv`;
  `ports/ledger.csv`). The jar holds three classes, one mixin config and a `pack.mcmeta` — no
  blocks, items, models, recipes or tags, so **nothing is carried**; the egg and the wall head
  are vanilla 26.3 states.
- **Carry-over vs agent port:** the agent port is the whole job (there is nothing to carry).
- **Why now:** rank 0, core, mechanics, and a behaviour the engine itself cannot express: the
  vanilla fight places its egg on the first kill only, and this is the one-mod-per-line addition
  that makes later kills do the same.

## Behaviour (upstream, file:line)

- `DragonEggMixin.java:32-38` injects at HEAD of `setDragonKilled`, i.e. **before** vanilla sets
  `previouslyKilled`: it computes
  `pos = getHeightmapPos(MOTION_BLOCKING, EndPodiumFeature.getLocation(origin))` (`:34`), and
  **if `previouslyKilled`** (`:35`) sets a dragon egg there (`:36`). So vanilla's first-kill egg
  stays vanilla's; this mod adds the egg on every later kill (at the same block, replacing an
  uncollected one).
- `:38` always calls `MoreDragonEggs.PlaceDragonHead(pos, level)`.
- `MoreDragonEggs.java:26-27` gates the head on `spawnHead`; `:29-31` walks down from that
  heightmap cell to the podium's bedrock; `:33-39` takes the nearest player's horizontal direction
  (`Direction.getNearest`, north when none); `:41-57` tries four clockwise directions, skipping one
  bedrock block, and places `minecraft:dragon_wall_head[facing=<dir>]` in the first air cell.
- `ServerConfig.java:13` — one key `spawnHead`, default **false**.
- Full analysis, incl. the 6.0 tip comparison: [`FINDINGS.md`](FINDINGS.md).

## Hooks (0.2.0)

| Moment | SDK method | What the glue does |
|---|---|---|
| A config is registered / read / changed / dropped | `Hooks::register_configs`, `config_loading`, `config_reloading`, `config_unloading` | Declares `moredragoneggs.conf` as a `Server` config (`config/moredragoneggs.conf`, default written when missing; a world's `serverconfig/` copy is read when present, as NeoForge's `ServerConfig` is), and keeps `spawn_head` from the text. |
| A world opened | `Hooks::server_started` | Resets the per-world watch (the retired bundle's `WorldPhase::WorldOpenReady`; the SDK moved that phase here, `hooks/notes.rs:2770`). |
| After a level's tick pass | `Hooks::level_tick_post` (server side only) | On the End's pass: the kill edge (see below), the counter, and the two `LevelRef::set_block` writes. |

**Why the kill is not a hook.** The SDK has no dragon-death moment: `living_death` /
`living_death_post` say so themselves ("The ender dragon uses a separate death sequence and fires
neither living death hook"), and `mob_killed` is only "the acting player's melee blow killed the
mob" (its call site is `attack_mob`). `dragon_egg_form` is the fight's **first** egg
(`dragon.rs:2841-2862`, guarded by `!previously_killed`), so it cannot be this mod's trigger. What
the API does expose is the fight's own memory (`DragonRef::previously_killed` =
`EnderDragonFight.hasPreviouslyKilledDragon`) and the level's occupant list, so the glue watches
the level, which is the faithful equivalent of the injection point: Horizon's `dragon_killed`
(= `setDragonKilled`) runs only from the dragon's removal — `tick_death`'s 200th tick and `/kill`
— and the arena's chunk ticket is held whenever a player watches the fight (`Fight::arena_watched`,
`dragon.rs:150-158`).

This is recorded as a **deviation with its evidence**, not a gap: the behaviour (an egg on every
kill after the first, the head on every kill) is complete.

## Runtime (`runtime.rs`, 13 tests)

Pure and unit-tested, unchanged from 0.1.0: config parsing/formatting (`spawn_head` and upstream's
`spawnHead`, default false), the TSV kill counter (`kills\t<n>`), the first-kill/no-egg rule
(`places_egg`), the world-seeding rule (`adopt`), the direction math (`Direction.getNearest` with
enum-order ties and north fallback, `getClockWise`), the head's descent to bedrock, and the
four-try head planner (air, skip one bedrock, blocked → clockwise, none). The glue only reads the
level and writes two blocks.

Glue tests live in `src/support.rs` (16): the first sight seeds the counter, a world whose first
kill predates the port seeds one, a fight that cannot answer still counts as presence, a dragon
that stays is not a kill, a dragon that leaves is not a kill by itself (0.2.5: disappearance
proves nothing), a respawned dragon arms nothing, a fight win queues exactly one kill (0.2.5), the five logger rules of 0.2.2 (config/world/
kill line formats, another mod's config queues nothing, our config queues exactly one line
once — see [Logger (0.2.2)](#logger-022-2026-12-11)), the two warn rules of 0.2.3
(could-not-place / could-not-write formats, clean paths emit no line — see
[Warn lines (0.2.3)](#warn-lines-023-2026-12-11)), and the two warn rules of 0.2.4
(no-podium-floor / no-air-cell formats, clean paths emit no line — see
[Warn lines 2 (0.2.4)](#warn-lines-2-024-2026-12-11)).

## State and config

- `config/moredragoneggs.conf` — registered as a `Server` config, so the game writes it with
  `spawn_head = false` when it is missing and reads it again for each world (a world's
  `serverconfig/moredragoneggs.conf`, when someone made one, wins for that world — as NeoForge's
  `ServerConfig` behaves). `spawnHead = true` (upstream's spelling) is accepted too.
- `<world>/horizon-mod-data/moredragoneggs/state.tsv` — one row `kills\t<N>`, written through the
  SDK's `world_data_files()` (atomic replace, copied and backed up with the save). It is re-read
  before each kill, so it is the source of truth (and the e2e can reset it); a missing or corrupt
  file counts as zero. The first time the port sees a world's dragon, it seeds the counter from
  the fight's `previously_killed` (`DragonRef::previously_killed`), so a world whose first kill
  predates the port still gets eggs.
- The counter has moved from 0.1.0's `<world>/moredragoneggs/state.tsv` to the SDK world-data
  folder. Same format, same semantics; **a world migrated from 0.1.0 starts its counter from the
  fight's own flag** (which is exactly right: `previously_killed` is true iff a dragon died there).

## Deviations (deliberate)

1. **The kill edge is the level's observation, not `Fight.killed`.** 0.1.0 read the pin-internal
   `Game.fight.killed` false → true edge. The SDK may not reach into the game, so the edge is "a
   dragon stood in the End at the last pass and is gone at this one, with a player still in the
   level". Same moment (the dragon's removal is where `dragon_killed` runs), same outcome; a
   level closing with nobody in it is explicitly not a kill.
2. **The counters are correlated per world open, not per process.** `server_started` resets the
   watch; the file itself is the memory, so switching worlds never carries a kill across.
3. **The head's candidate players are the End's own list** (`LevelRef::online_players`), where
   0.1.0 also considered the window's own body unconditionally. In single player the body is in
   that list, so the nearest-player answer is unchanged; in a dedicated server it is the same set.
4. **The egg cell is the engine's `MOTION_BLOCKING` height** (`surface_heights`), which is
   upstream's `getHeightmapPos(MOTION_BLOCKING, …)`; it is not rebuilt from
   `full_collision || legacy_solid` (0.1.0's first version), which is the predicate the engine
   itself uses for vanilla's first egg (`dragon.rs` `dragon_killed`, pin `11cd443`). Correction
   at `11cd443`: the earlier claim that the engine counts thin blocks such as lanterns did not
   hold in the recut run — with a lantern on the podium cell the port's egg replaced the lantern
   at y=66, so the returned height did not include it (`e2e-default-lantern-attempt.log`). The
   e2e marker is therefore stone, which every definition counts (egg at marker+1, y=67); the
   port still defers to `surface_heights` either way, so its cell is the engine's by
   construction.
5. **Logging restored in 0.2.2; the warn lines in 0.2.3 and 0.2.4.** 0.1.0 wrote
   `log::info!/warn!` lines for the config, the world and each kill. At `11cd443` the SDK
   exports a logger (`Messages::console_log`), so the three info diagnostics are restored
   (see [Logger (0.2.2)](#logger-022-2026-12-11)) and, since 0.2.3, so are 0.1.0's
   `could not place …` and counter-write warns at WARN level (see
   [Warn lines (0.2.3)](#warn-lines-023-2026-12-11)). Since 0.2.4 the last two 0.1.0 warns
   are restored too — `no podium floor at 0,0` and `no air cell for the dragon head …` (see
   [Warn lines 2 (0.2.4)](#warn-lines-2-024-2026-12-11)). No 0.1.0 diagnostic remains unrestored.
6. **The head is placed in the same pass** as the egg rather than via upstream's 0-tick
   `TickTask`; the cell and the facing are the same.
7. ~~**A `/summon`ed dragon counts as a kill**~~ **Closed in 0.2.5**: the kill signal is now
   `dragon_fight_won`, asked inside the engine's `dragon_killed` on every fight win (fight
   dragon only). A summoned dragon's removal never reaches it. See [Fight-only trigger
   (0.2.5)](#fight-only-trigger-025-2026-12-15).

## Gaps

| Gap | What it costs | Shape of the fix |
|---|---|---|
| ~~**No in-game run for 0.2.0.**~~ **Closed at `11cd443` (0.2.1).** The recut ran `tools/e2e.sh` on a launcher-built game (`ports/tools/launcher-game.sh build moredragoneggs`, slot-leased): MODE=default and MODE=head PASS + EXIT:0 on both kill paths, SELFTEST=1 FAIL + EXIT:1, and the CONTROL_GAME (unmodified) leg placed no second-kill egg. Transcripts: `../_shared/evidence/moredragoneggs/repin-11cd443/e2e-*-11cd443.log`. See [Recut to pin 11cd443](#recut-to-pin-11cd443-021-2026-12-11). | — (closed) | — |
| ~~**No logger.**~~ **Closed at `11cd443` (0.2.2).** `Messages::console_log` exists at this pin; the config, world and kill lines are restored and parsed from the game log in every e2e leg (`../_shared/evidence/moredragoneggs/logger/e2e-*-logger.log`). See [Logger (0.2.2)](#logger-022-2026-12-11). | — (closed) | — |
| ~~**`acquire`-level error detail is invisible.**~~ **Closed at `11cd443` (0.2.3).** `set_block` returning `Ok(false)`/`Err` (or a missing block state) now queues the 0.1.0 `could not place {name} at {pos:?}` line at WARN level (`place_warn_line`); a landed placement emits none. See [Warn lines (0.2.3)](#warn-lines-023-2026-12-11). | — (closed) | — |
| ~~**The counter's write is best-effort (and silent).**~~ **Closed at `11cd443` (0.2.3).** A failed `world_data_files().write` now queues `could not write state.tsv: {error}` at WARN level (`write_warn_line`) on both the seed and the kill write, while the kill's egg/head still land; the count itself is still lost for that kill (the file is re-read next kill, and the fight's flag still seeds a fresh world). See [Warn lines (0.2.3)](#warn-lines-023-2026-12-11). | — (closed; retry semantics unchanged) | — |
| ~~**The podium/head silent paths.**~~ **Closed at `11cd443` (0.2.4).** A `podium_top` that cannot answer now queues `no podium floor at 0,0` and a four-try head search with no air cell queues `no air cell for the dragon head around {base:?}`, both at WARN level (`podium_warn_line` / `head_air_warn_line`); landed placements emit none. The no-air-cell line is proven in game (kill 4, all four candidate cells stone, egg lands); the podium line is unit-proved (no deterministic in-game trigger — see [Warn lines 2 (0.2.4)](#warn-lines-2-024-2026-12-11)). **In-game proof superseded in 0.2.5**: that leg rode the summoned deviation; with the fight-only trigger the no-air-cell warn is unit-proved and its in-game trigger is `blocked(no genuine-fight trigger: place_podium rewrites the candidate cells inside dragon_killed)`. | — (closed as unit-proved; in-game trigger blocked) | — |
| **Config reload is file-driven only.** `config_reloading` fires when the game polls the file (once a second); there is no `/reload` hook for a mod's own file. | Upstream reloads on a datapack reload; here a second's delay is possible. | Nothing to do; it is the SDK's documented behaviour. |
| **`spawn_head` cannot be toggled per player.** It is a server config, as upstream's `ServerConfig` is. | — | Not a gap; noted so it is not "fixed" into a client option. |
| ~~**A dragon summoned with `/summon` in the End counts as a kill.**~~ **Closed at `7ec3f5b` (0.2.5).** No `DragonRef` fight-dragon predicate exists at this pin either (`phase`/`alive_crystals`/`previously_killed`/`set_phase` only; `native_dragon_refs.rs:54-72` answers the fight for any dragon in the End). The equivalent exists as a trigger: `dragon_fight_won` fires inside `dragon_killed` on every fight win, fight dragon only. The hook queues the win; the End pass consumes it. Summoned kills now count nothing, proven in game in both modes (GH default + local head). See [Fight-only trigger (0.2.5)](#fight-only-trigger-025-2026-12-15). | — (closed) | — |

## Upstream defects fixed

None found in this pass. The artefact is internally consistent: the mixin's injection point
(`setDragonKilled` HEAD) matches the flag it tests (`previouslyKilled`, still false on the first
kill), the config key it reads (`ServerConfig.spawnHead`) is the one the class uses, and the block
it places (`dragon_wall_head[facing=…]`) has exactly the four horizontal `facing` values
`Direction.getNearest` can produce. Nothing was rebalanced or dropped.

## Migration to the SDK format (0.2.0, 2026-11-18)

Horizon's mod-API merge (#16941, launcher ≥ 0.2.70) retired `.hnmod`: a native mod is now one flat
`.hmod` — `horizon-mod.toml` (`api = "0.2"`) + `Cargo.toml` + `src/lib.rs` with one
`#[mod_api::horizon_mod] impl Hooks` + `assets/`/`data/` when the mod carries content. **Version
0.2.0 is the same behaviour as an SDK package, and this is a first publication** (there is no
closed submission to supersede).

Pins: SDK nightly `0b14f8acfd97fa2c750e42795249dcc981178ca4` (2026-11-18, package format 6,
`content_api` "0.2"), mixins `e59da9094f0c2fdda6c627fe9eff22dec6a906f0`; `cargo-horizon-mod` from
`horizon-rust/horizon@main`. The pinned SDK is cached in-tree at `../_shared/sdk/0b14f8a/` and
fetched into `.horizon/sdk/` (gitignored) by the build.

### File map (0.1.0 → 0.2.0)

| 0.1.0 path | Now | Evidence |
|---|---|---|
| `mixins/moredragoneggs/runtime.rs` | `src/runtime.rs`, **copied with `cp`, `cmp`-checked** | `retired-hnmod-0.1.0/mixins/moredragoneggs/runtime.rs` |
| `mixins/moredragoneggs/support.rs` (glue) | `src/support.rs` (the same responsibilities, typed: config, kill watch, head planner, per-world counter) + `src/lib.rs` (the one `Hooks`) | `retired-hnmod-0.1.0/mixins/moredragoneggs/support.rs` |
| `mixins/moredragoneggs/{about,world,level_tick}.rs` (one-line helpers) | gone: one `Hooks` method each, no helper files | same folder |
| `mixins/moredragoneggs/horizon-mixin.toml` (2 `[[module]]`, 3 `[[injection]]`) | no plan: the manifest's `[native]` pins and typed methods | same folder |
| `compatibility.json`, `rust-toolchain.toml` | `[native]` in `horizon-mod.toml`; the pinned commit decides the toolchain | `retired-hnmod-0.1.0/` |
| `tools/horizon.py`, `tools/package.py`, `tools/audit/`, `tools/__pycache__`, `Cargo.toml` (old), `AGENTS.md` (old), `README.md` (old), `Cargo.lock` | deleted/moved: staging, `.hnmod` packaging and the source-audit crate belong to the retired format; the lock is never packed | `retired-hnmod-0.1.0/` (the lock is **not** kept) |
| — | `horizon-mod.toml`, `LICENSE`, `LICENSE-NOTICE.md`, `.gitignore` (`/target`, `/.horizon`, `/Cargo.lock`) | new |

**Kept unchanged:** `tools/e2e.sh` (the scenario; two launch-line edits and the SDK paths, see the
traps), `notes.md`, `FINDINGS.md`, `REPIN-AUDIT.md`.

### Helper → hook table (every retired injection and module)

| 0.1.0 injection (hook, API) | 0.2.0 home |
|---|---|
| `about-to-start` (`server_about_to_start` v1, HEAD; `about.rs`) — read/create `config/moredragoneggs.conf` with `Game::native_config_dir()` + `std::fs`, `log::info!` | `Hooks::register_configs` + `config_loading` + `config_reloading` + `config_unloading` → `support::{Core::config_file, config_loaded, config_unloaded}`. The SDK's own NeoForge equivalent (`registerConfig` / `ModConfigEvent.*`) writes the default file, reads a world's `serverconfig/` copy, and re-reads on change. |
| `world-lifecycle` (`world_lifecycle` v1, HEAD; `world.rs`) — remember the world dir, read `<world>/moredragoneggs/state.tsv`, reset the caches | `Hooks::server_started` → `support::Core::new_world` (the SDK moved `WorldPhase::WorldOpenReady` to `server_started`); the counter is read on demand through `world_data_files()`, so no path has to be remembered. |
| `end-level-tick` (`level_tick_post` v1, HEAD; `level_tick.rs`) — the `Fight.killed` edge, the counter, the egg and the head | `Hooks::level_tick_post` (server side) → `support::Core::pass` (reads, under the lock) + `support::place` (the two writes, after it is dropped). |
| `[[module]] runtime` (`runtime.rs`, injected as `crate::game::moredragoneggs`) | `src/runtime.rs`, an ordinary `pub mod runtime;` — byte-identical. |
| `[[module]] state` (`support.rs`, injected as `crate::game::moredragoneggs_state`) | `src/support.rs`, a private module of this crate: no `//!`-free constraint, no game module. |

**Pin-internal reads and the SDK home each one got** (the wire that had to be re-routed):

| 0.1.0 (pin internals) | 0.2.0 (typed API) |
|---|---|
| `game.fight.killed` (the false → true edge) | the level's dragon observation (`LevelRef::all_entities`, `EntityRef::kind`), see *Deviations* 1 |
| `game.fight.previously_killed` | `DragonRef::previously_killed` (the fight's `hasPreviouslyKilledDragon`) |
| `game.dragon.is_none()` (the "arena not loaded yet" guard) | the same presence check |
| `game.native_surface_heights(…, MotionBlocking)` | `WorldEditServerHost::surface_heights` |
| `game.pack.assets.registry` state lookup (`state_of`: default state + `descriptor.properties.insert`) | `BlockStatesHost::block_state_id("minecraft:dragon_wall_head[facing=south]")` — one `/setblock`-syntax string |
| `game.world.loaded(x, z)` + `game.world.block(…)` + the registry's state names | `LevelRef::block` (`None` when unloaded) + `BlockKey::id` |
| `game.native_set_block(dimension, pos, state, flags::UPDATE_ALL)` | `LevelRef::set_block(host, pos, state, BlockUpdateFlags::NEIGHBORS \| CLIENTS)` |
| `game.player` + `game.native_server_players()` (filtered to the End) | `LevelRef::online_players` (the End's own player list) |
| `Game::native_config_dir()` + `std::fs` | `register_configs` / `ConfigFiles` |
| `game.native_world_dir()` + `std::fs` + hand-rolled `state.tsv.tmp` + rename | `ConfigServerHost::world_data_files()` (`ConfigFiles::{read, write}`, atomic replace) |
| `static CORE: Mutex<Option<Core>>` in the injected module | a `Mutex<Core>` field on the mod struct (the macro boxes one `Default` instance per session; `Hooks` is `Send + Sync`) |
| `log::info!/warn!` | dropped — no logger, no crate (see Gaps) |

### The ladder (all inside one build slot, `CARGO_INCREMENTAL=0`, no `--target-dir`)

Evidence: `../_shared/evidence/moredragoneggs/sdk-*.log`.

| Step | Command | Result |
|---|---|---|
| runtime only, before any glue | `cargo test --offline` with `src/lib.rs` = `pub mod runtime;` | **13 passed**, 0 failed (`sdk-test-runtime-only.log`) |
| glue red | same, `observe` = `todo!()` | **13 passed; 8 failed**, all `not yet implemented` (`sdk-test-red-glue.log`) |
| glue green | `cargo test --offline` | **21 passed**, 0 failed (`sdk-test.log`) |
| lints | `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`sdk-clippy.log`) |
| format | `cargo fmt --check` (**not** `--all`: that checks the fetched SDK) | exit 0 (`sdk-fmt.log`) |
| package | `rm -f Cargo.lock && cargo horizon-mod build` | `SDK 0b14f8a … in ./.horizon/sdk` / `Built ./target/horizon-mod/moredragoneggs.hmod` (`sdk-build.log`) |
| registry check | `cargo horizon-mod check moredragoneggs.hmod` | `moredragoneggs 0.2.0 (native-mod, format native-1/0b14f8ac…/e59da909…, for 26.3)` / `18549 bytes, SHA-256 2438ada0…7345f3, unsigned`, **EXIT 0** (`sdk-check.log`) |
| fits the pinned build | `cargo horizon-mod fits moredragoneggs.hmod --build nightly` | `More Dragon Eggs:` / `0b14f8a  made for`, **EXIT 0** (`sdk-fits.log`) |
| reproducible | a second `rm -f Cargo.lock && cargo horizon-mod build` | same 18,549 B, same sha256, `cmp` identical (`sdk-build-second.log`, `sdk-sha256.txt`) |
| `runtime.rs` untouched | `cmp` against the retired file, and `unzip -p moredragoneggs.hmod src/runtime.rs \| sha256sum` | `4e4c896c…5c2f59` three times (`sdk-runtime-identical.txt`) |
| package contents | `unzip -l moredragoneggs.hmod` | 9 entries: `horizon-mod.toml`, `Cargo.toml`, `LICENSE`, `LICENSE-NOTICE.md`, `README.md`, `src/lib.rs`, `src/runtime.rs`, `src/support.rs`, `uses.json`; **no `Cargo.lock`** (`sdk-entries.txt`) |
| what it uses | `unzip -p moredragoneggs.hmod uses.json` | 119 entries: 6 hooks (+ their fields), 18 methods, 31 handles, 14 traits, 41 types, `capability:registries`, `macro:horizon_mod` (`sdk-uses-summary.txt`, `sdk-uses-from-package.json`) |

### Package

`moredragoneggs.hmod` — **18,549 B**, sha256
`2438ada0a407e713683e4d377796b066954762e0ebc64acf1046d4e2e27345f3`, 9 entries, reproducible
(two builds `cmp`-identical). `check` and `fits` both exit 0.

### Traps this migration hit (new to this port)

1. **`WorldPhase::WorldOpenReady` does not exist in the SDK.** At `0b14f8a` the enum has only
   `WorldOpenFailed`, `WorldCloseFinal` and `WorldCloseFailed` (`world/types.rs:1124-1137`), and
   the open phase moved to `Hooks::server_started` (`hooks/notes.rs:2770`: "a mod that matched
   `WorldOpenReady` in `world_lifecycle` implements `server_started` instead, fired at the same
   moment"). Porting the old `match event.phase` verbatim would compile only for the failure arms
   and reset nothing per world.
2. **There is no dragon-death hook, and the docs say so.** `living_death_post` ends with "The
   ender dragon uses a separate death sequence and fires neither living death hook"; `mob_killed`
   is the player's melee blow on a regular mob. Do not spend a run looking for the event — plan
   the level observation instead.
3. **`dragon_egg_form` is the FIRST egg only** (`dragon.rs:2847-2862`, `!previously_killed`), so it
   cannot be the mod's per-kill trigger; it is, however, the exact cell the fight uses, which is
   why `MOTION_BLOCKING` at the origin agrees with it.
4. **The kill moment is the dragon's removal, not the killing blow.** `dragon_killed` runs on
   `tick_death`'s 200th tick (`dragon.rs:2792-2800`, ten seconds after the health ran out) and
   immediately on `/kill` (`:3944-3960`). A port that keys on `DragonPhase::Dying` never sees
   `/kill` — and `/kill` is exactly how the e2e ends a fight.
5. **"The dragon is gone" is not a kill on its own.** A level closing with nobody in it removes
   the dragon too (`entity_leave_level`'s own doc lists it), so the edge needs a player in the
   level; the arena's chunk ticket is held only while someone watches (`dragon.rs:150-158`), which
   is what makes that guard sound rather than lucky.
6. **`LevelRef::all_entities` reports the dragon's eight parts as entities of the dragon's kind**,
   so the question is "was *any* entity of that kind present", never a count.
7. **`block_state_id` reads `/setblock` syntax** (`BlockStateParser.parseForBlock`,
   `host/block_states.rs:14-27`), so the head is one string
   (`minecraft:dragon_wall_head[facing=south]`) and 0.1.0's registry-descriptor plumbing is dead
   code, not a rewrite.
8. **`Config::new(..).file("moredragoneggs.conf")` is what keeps upstream's file name.** Without
   `.file(..)` the SDK writes `moredragoneggs-server.toml` and the documented config is never
   read.
9. **The per-world counter moved** from `<world>/moredragoneggs/state.tsv` to
   `<world>/horizon-mod-data/moredragoneggs/state.tsv` (`world_data_files()`). The e2e's `STATE`
   had to move with it: a stale path reads "missing", which looks exactly like "the port never
   counted".
10. **A lock guard must not span the world writes.** The reads (`all_entities`, `surface_heights`,
    `block`) run under the state lock; the two `set_block` calls run after it is dropped, because a
    world write dispatches the game's other hooks and could re-enter ours (`accelerateddecay` hit
    the same shape).
11. **The automatic remote build forward cannot run the documented command.** `build-slot.sh run`
    without `BUILD_LOCAL=1` forwarded to the second box, where the brief's `cd ports/moredragoneggs`
    fails (`cd: ports/moredragoneggs: No such file or directory`) because the runner already
    `cd`s into the synced port. Every SDK step here therefore ran with `BUILD_LOCAL=1`.
12. **`cargo test`/`clippy` re-create `Cargo.lock`.** The delete must be in the *same* shell line
    as `horizon-mod build`; a lock left from a test run is packed and changes the sha256 (the
    brief's trap 5). `build` was run twice to prove the artifact is stable.

### Changelog (for the submission PR)

> **First publication.** More Dragon Eggs 5.0 (`Darkere/moredragoneggs`, MIT) for Horizon 26.3,
> built against the mod SDK `0b14f8acfd97fa2c750e42795249dcc981178ca4` (`api = "0.2"`, mixins
> `e59da909…`). One flat `.hmod`: `horizon-mod.toml` + `Cargo.toml` + `src/lib.rs` (the one
> `impl mod_api::Hooks`) + `src/runtime.rs` (the pure rules, 13 tests) + `src/support.rs` (the
> glue, 8 tests) — no `assets/`/`data/`, because the egg and the wall head are vanilla 26.3
> states.
>
> A dragon egg appears at the End exit podium on every ender-dragon kill **after the first**
> (vanilla's first-kill egg is untouched), and with `spawn_head = true` in
> `config/moredragoneggs.conf` (default `false`) a `dragon_wall_head` is placed beside the podium
> facing the nearest player, on every kill. The egg's cell is the engine's `MOTION_BLOCKING`
> height at the podium origin, which is upstream's `getHeightmapPos(MOTION_BLOCKING, …)`.
>
> What changed for `api = "0.2"`: the `.hnmod` container and its three hook helpers became typed
> `Hooks` methods (`register_configs`, `config_loading`, `config_reloading`, `config_unloading`,
> `server_started`, `level_tick_post`); the pin-internal `Game.fight` read became the level's own
> dragon observation plus the SDK's `DragonRef::previously_killed`; block reads/writes, surface
> heights, players and the per-world counter go through the typed host API
> (`LevelRef::{block,set_block,online_players}`, `WorldEditServerHost::surface_heights`,
> `world_data_files()`); and the counter moved to
> `<world>/horizon-mod-data/moredragoneggs/state.tsv` (same `kills<TAB><n>` format).
> `src/runtime.rs` is byte-identical; the config file name and its one key are unchanged.
> Local-only until the maintainer approves publishing.

## Verification (0.2.0, historical — superseded by the 11cd443 recut below)

| Check | Command | Result |
|---|---|---|
| Runtime unit tests (SDK crate) | `cargo test --offline` | **21 passed**, 0 failed (13 `runtime::`, 8 `support::`) — `evidence/moredragoneggs/sdk-test.log` |
| Lints | `cargo clippy --all-targets --offline -- -D warnings` | exit 0, 0 warnings (`sdk-clippy.log`) |
| Formatting | `cargo fmt --check` | clean (`sdk-fmt.log`) |
| Package | `rm -f Cargo.lock && cargo horizon-mod build` | `target/horizon-mod/moredragoneggs.hmod`, EXIT 0 (`sdk-build.log`) |
| Registry check | `cargo horizon-mod check moredragoneggs.hmod` | `moredragoneggs 0.2.0 (native-mod, format native-1/0b14f8a…/e59da90…, for 26.3)`, 18,549 B, sha256 `2438ada0…7345f3`, **EXIT 0** (`sdk-check.log`) |
| Fits the pinned build | `cargo horizon-mod fits moredragoneggs.hmod --build nightly` | `0b14f8a  made for`, EXIT 0 (`sdk-fits.log`) |
| `runtime.rs` untouched | `cmp` + `unzip -p … src/runtime.rs \| sha256sum` | `4e4c896c…5c2f59` (`sdk-runtime-identical.txt`) |
| Skills line | `python3 ports/tools/check-skills.py --notes ports/moredragoneggs --strict` | PASS |

### Not re-run in this migration (0.2.0 — the in-game leg was closed by the 0.2.1 recut)

- **The in-game e2e** (`tools/e2e.sh`, `MODE=default|head`, the state-reset control, the optional
  unmodified-game control leg) — it needs a game the launcher built
  (`horizon-launcher native-build . --trust-native-code`) and `horizon-launcher` was not installed
  in this environment at 0.2.0 time. Closed at `11cd443` in the recut below: all legs green.
- **The staged ladder** (`tools/horizon.py stage/check/test/build`) — those tools are deleted with
  the retired format.

## 0.1.0 verification (historical, `.hnmod`, pin `c9d474d` / `83ad384f`)

Run 2026-11-04 against pin `c9d474dd9116e84c243f8992d75c11314df56f06`
(`nightly-source/2026-11-01-c9d474d`), horizon-mixins
`d9c83d7096b7ea5b83678da2efdfd6161f74997e`, rustc 1.95.0. Every command ran under
`flock /tmp/opencode/campaign-build.lock` with `CARGO_INCREMENTAL=0`.

### 1. Standalone crate — pass

```
$ cargo fmt --all --check                 # exit 0
$ cargo test --locked --offline           # 13 passed; 0 failed
$ cargo clippy --workspace --all-targets --locked --offline -- -D warnings   # exit 0
```

### 2. Staged ladder — pass, 0 warnings

```
$ python3 tools/horizon.py stage --horizon <campaign>/horizon   # stage_changed: true, 63.3 s
$ python3 tools/horizon.py check                                # cargo_exit: 0, 0 warnings
$ python3 tools/horizon.py test                                 # 13 passed; 531 filtered out
$ python3 tools/horizon.py build                                # cargo_exit: 0
$ python3 tools/package.py
  target/moredragoneggs-0.1.0.hnmod, 10,204 B, sha256 69326ecd…3583f
```

### 3. In-game e2e — pass, both modes (`tools/e2e.sh`, exit 0)

The scenario kills the dragon with `/kill @e[type=minecraft:ender_dragon]` (the pin's
`kill_dragon` → `setDragonKilled`), removes the vanilla first egg, respawns the dragon with four
summoned end crystals plus one real right-click on an obsidian post, and kills again.

| Phase | `kills` in state.tsv | egg at (0,66,0) | wall heads | verdict |
|---|---|---|---|---|
| kill 1 (default) | 1 | vanilla egg (yes) | 0 | no port egg, no head |
| kill 2 (default) | 2 | **port egg (yes)** | 0 | port adds what vanilla no longer does |
| kill 3, state reset to 0 (default) | 1 | **none** | 0 | control: no counter → no egg |
| kill 1 (head) | 1 | vanilla egg (yes) | **1** at (0,65,1) `facing=south` | head on the first kill, player direction |
| kill 2 (head) | 2 | port egg (yes) | 1 | egg + head |
| kill 3, state reset to 0 (head) | 1 | **none** | 1 | counter still drives the egg |

Why it can fail: the second-kill egg is not vanilla's (vanilla places no egg after the first
kill; the first egg was removed), and the state-reset phase turns the port's own egg off by
resetting the file — an implementation that ignored the counter, or one that never placed the
block, fails one of the two assertions. The first-kill *vanilla* egg cannot discriminate the port
(both write the same cell), so the run removes it before the differential.

### 4. Harness findings (0.1.0, kept for the next fight/dragon port)

- `ctl state`'s `fight` section is the **window client's** copy; in single player the fight is
  simulated on the integrated server thread, so `dragon`, `killed` and `exit_portal` read `null`
  there even while the fight runs. Use `execute if entity @e[type=…]`, `/kill` feedback and
  `ctl blocks`.
- `/kill @e[type=minecraft:ender_dragon]` reaches the fight's `setDragonKilled` immediately (no
  death animation), exactly the upstream injection point.
- The dragon respawn ritual works headless: `/summon minecraft:end_crystal` at
  `(.5, origin+1, ±3.5)` / `(±2.5, origin+1, .5)`, then one real right-click with an end-crystal
  stack on any bedrock/obsidian block with air above. The respawn completes in ~520–600 ticks.
- `ctl give` + `ctl use-item` place the end crystal even when `ctl select minecraft:end_crystal`
  reports "no minecraft:end_crystal in the inventory".

## Files

```
horizon-mod.toml          the only manifest: id, version 0.2.5, api 0.2, side both, [native] pins (7ec3f5b)
Cargo.toml                one crate; the only dependency is horizon-mod-api from .horizon/sdk/
src/lib.rs                the one #[mod_api::horizon_mod] impl Hooks: 6 methods
src/support.rs            the glue + 16 tests (7 kill watch incl. the 0.2.5 fight-win queue, 5 logger, 4 warn lines)
src/runtime.rs            the pure engine + 13 tests, byte-identical to the retired bundle
LICENSE, LICENSE-NOTICE.md, README.md, AGENTS.md, .gitignore
FINDINGS.md, REPIN-AUDIT.md, notes.md
tools/e2e.sh              fail-capable scenario (GAME=, MODE=default|head, SELFTEST=1,
                          CONTROL_GAME=); run green at 11cd443 in the recut and logger slices
                          below (logger assertions parse the game log's latest.log)
moredragoneggs.hmod       the deliverable: 22,808 B, sha256 e292c0db…cce2eb, 9 entries
```

No `assets/` or `data/`: the egg and the wall head are vanilla 26.3 states.

## Recut to pin 11cd443 (0.2.1, 2026-12-11)

Old-pin wave recut (owner ruling 2026-12-11): the 0.2.0 package named the retired pin
`0b14f8acfd97fa2c750e42795249dcc981178ca4`, whose assets answer 404, so it was frozen and
unbuildable. `ports/tools/repin-port.sh moredragoneggs --bump patch --apply` moved it to
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (mixins unchanged
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`, `api = "0.2"`, package format 6, game 26.3 — the move
is strictly additive). Evidence: `../_shared/evidence/moredragoneggs/repin-11cd443/`
(`repin-print-diff.log`, `repin-apply.log`, ladder `sdk-*.log`, e2e `e2e-*.log`).

**Repin diff:** version `0.2.0` → `0.2.1`; `[native] horizon` `0b14f8a…` →
`11cd4438…`; staged `.horizon/sdk` refreshed to sdk `11cd443` (the `horizon-mod-point-shape`
crate dropped from the staged api list, retired-pin cache removed). **No source change:**
`src/runtime.rs` is byte-identical (sha256
`4e4c896c720a63ea89188c04a6ced3f5a383ae8b9733c6424f7e98c5365c2f59`, packed and on disk, see
`sdk-runtime-identical.txt`), and `src/lib.rs`/`src/support.rs` match the launcher-built game
byte for byte. No additive-API glue fix was forced, so no TDD-red defect was recorded for the
Rust code; the only code changed in this slice is the `tools/e2e.sh` harness (below).

### Ladder at 11cd443 (slot-leased, `CARGO_INCREMENTAL=0`, no `--target-dir`)

| Step | Result |
|---|---|
| `cargo test --offline` | **21 passed**, 0 failed (`sdk-test.log`, EXIT:0) |
| `cargo clippy --all-targets --offline -- -D warnings` | exit 0, 0 warnings (`sdk-clippy.log`) |
| `cargo fmt --check` | exit 0 (`sdk-fmt.log`; the earlier stale 0-byte log was renamed preserved, see `recut-stale-logs.txt`) |
| `rm -f Cargo.lock && cargo horizon-mod build` ×2 | byte-identical, `cmp` clean (`sdk-build.log`, `sdk-build-second.log`, `sdk-reproducible.txt`); no `Cargo.lock` packed (9 entries, `sdk-entries.txt`) |
| `cargo horizon-mod check` | `moredragoneggs 0.2.1 (native-mod, format native-1/11cd4438…/e59da909…, for 26.3)`, **18,551 B**, sha256 `27c32a45a10039e391db55aa4549c30c70aa6788d1523b98ae8c8ed7fabc3035`, EXIT:0 (`sdk-check.log`) |
| `cargo horizon-mod fits … --build 11cd4438…` (`HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | `11cd443  made for`, EXIT:0 (`sdk-fits.log`; `--build nightly` exits 2 at this pin, kept in `sdk-fits-nightly-attempt.log`) |
| `verify-sdk-package` | 1/1 verified (`verify-sdk-package.log`) |

Package: `moredragoneggs.hmod` — **18,551 B**, sha256
`27c32a45a10039e391db55aa4549c30c70aa6788d1523b98ae8c8ed7fabc3035`, 9 entries, reproducible.
Publishable: yes, subject to maintainer approval (MIT, rank 0; local-only until approved, §8).
This slice publishes nothing.

### In-game legs at 11cd443 — both kill paths, both modes (the gap this recut closes)

Game: launcher-built at the pin (`launcher-game.sh build moredragoneggs` →
`~/.cache/horizon-e2e/11cd443/moredragoneggs/horizon-client`, control =
`…/11cd443/control/horizon-client`; `launcher-build.log`). Every leg ran through
`build-slot.sh e2e` (`BUILD_LOCAL=1`, so the lease stayed on this box), never a bare run.
No screenshot was taken (`--headless` has no renderer); every claim below is a parsed
`ctl blocks`/`ctl block` readback or the mod's own state file, quoted in the logs.

**Which kill path each leg proves.** Every mode runs the same three kills: kill 1 = `/kill`
command removal (immediate `dragon_killed`); kill 2 = the **natural** path — a player-sourced
`/damage … by @s` killing blow → Dying phase → `tick_death` removal on its 200th tick →
`dragon_killed`; kill 3 = `/kill` again after resetting the counter file to 0. The mod's
trigger is the dragon's removal observed in `level_tick_post`, the observable both engine
paths share, so egg/head placement on kill 2 proves the natural path and on kills 1/3 the
`/kill` path.

| Leg (log) | Parsed verdicts |
|---|---|
| MODE=default (`e2e-default-11cd443.log`) **PASS + EXIT:0** | Kill 1 (`/kill`): vanilla egg at y=66, `kills\t1`, 0 heads. Vanilla egg removed, stone marker set at 66 (readback `"block":"minecraft:stone"` before kill 2). Kill 2 (natural): `Applied 100000.0 damage`, dragon removed after 400 ticks of polling, **port egg at y=67** (heightmap above the stone), `kills\t2`, 0 heads. Kill 3 (`/kill`, counter reset to 0): **no egg**, `kills\t1`. Same log then runs the CONTROL_GAME leg: unmodified game, kill 2 → `control egg after kill 2: none`, PASS — the unmodified game refuses/places no second-kill egg, so the egg is the port's. |
| MODE=head (`e2e-head-11cd443.log`) **PASS + EXIT:0** | Kill 1 (`/kill`): `dragon_wall_head` at (0,65,1) `facing=south,powered=false`, then cleared. Kill 2 (natural): port egg at y=66, `kills\t2`, and a **fresh** south head at (0,65,1) (cell had been cleared), then cleared. Kill 3 (`/kill`, reset): no egg, `kills\t1`, fresh south head again. Player repositioned south of the podium before kills 2/3 so the nearest-player facing is deterministic. |
| SELFTEST=1, MODE=default (`e2e-default-selftest.log`) **FAIL + EXIT:1** | The inverted kill-2 assertion fails exactly as designed: `FAIL: SELFTEST: the port placed the second-kill egg as it should`. The scenario can fail. |

Attempts kept in the same evidence dir (never hand-edited): `e2e-default-debug*.log` and
`e2e-default.log` (prior agent: sourceless `/damage`, dragon still present at +500 ticks),
`e2e-default-lantern-attempt.log` (egg replaced the lantern at y=66 — see Deviation 4),
`e2e-default-stone-attempt.log` (kill 2 correct, kill 3 egg because the harness reset wrote a
guessed `game/saves/…` path — see harness findings), `e2e-head-config-attempt.log` (no head:
wrong config root), `e2e-*-first-pass.log` (passing runs before the final harness tightening).

**Harness findings this recut measured (all in `tools/e2e.sh`, no port-code change):**

1. **A sourceless `/damage` does not hurt the dragon.** `damage @e[type=minecraft:ender_dragon]
   100000` replies "Applied 100000.0 damage" but applies nothing: at the pin,
   `command_damage_dragon` sets `counts` only for a player cause or an explosion type, and
   `hurt_from` returns `Landed{full:false}` without touching health when `counts` is `None`
   (pin `dragon.rs` `command_damage_dragon`/`hurt_from`). With `by @s` the blow lands,
   `handleKillingBlow` enters Phase::Dying, and `tick_death` removes the dragon 200 ticks
   later (`dragon/death.rs`) — the genuine natural path. `ctl entities` omits the fight
   dragon, so a melee loop has nothing to target (the prior agent's 60-swing loop, kept in
   `e2e-default-debug4.log`).
2. **The Server-config root in a launcher build is the game cwd's `config/`, not
   `$HORIZON_HOME/config`.** The game created its default (`spawn_head = false`) at
   `$SCRATCH/config/moredragoneggs.conf`; the harness now writes the config post-launch to
   every candidate root (cwd `config/`, `$HORIZON_HOME/config`, every existing conf, and the
   world's `serverconfig/`) and waits for the reload poll. In-game readback in the logs.
3. **The state file and the world live under the launch cwd, not `$HORIZON_HOME`.** Real path:
   `$SCRATCH/saves/MDEggsE2E/horizon-mod-data/moredragoneggs/state.tsv`. The harness now
   discovers it with `find` before writing the reset (a guessed `game/saves/…` decoy silently
   defeated the first stone-marker run's kill-3 control).
4. **Stone, not lantern, is the heightmap marker at this pin** (Deviation 4 above): stone at
   66 before kill 2 (readback printed), egg at 67.

### Changelog (0.2.1, for the submission PR)

> **Re-cut to SDK `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…`, `api = "0.2"`).
> No behaviour or source change: `src/runtime.rs` byte-identical, the same 21 unit tests, the
> same 18,551 B flat `.hmod` shape (sha256 `27c32a45…3035`). What is new is proof: the in-game
> scenario now runs at this pin on a launcher-built game and passes on **both** kill paths —
> the natural death (`tick_death` removal after a player-sourced killing blow) and `/kill`
> removal — in both modes (egg on every kill after the first at the engine heightmap cell;
> south-facing wall head on every kill with `spawn_head = true`, cell cleared between kills),
> with `SELFTEST=1` inverting to FAIL/EXIT:1 and the unmodified control game placing no
> second-kill egg. Local-only until the maintainer approves publishing.

## Logger (0.2.2, 2026-12-11)

The no-logger gap closed at pin `11cd443`: the SDK surface does carry a logging route. The
0.1.0 diagnostics (config, world, kill — formats recovered from
`../_shared/evidence/moredragoneggs/retired-hnmod-0.1.0/mixins/moredragoneggs/support.rs:76-80,108-112,184,271`)
are restored through it and parsed verbatim from the game log in every e2e leg. Evidence:
`../_shared/evidence/moredragoneggs/logger/` (`sdk-*.log`, `e2e-*-logger.log`,
`launcher-build.log`, `verify-sdk-package.log`; the first combined run's harness-bug attempts
are kept as `e2e-*-attempt-bootcount.log` — see the harness note below).

### Route verdicts (grepped at `11cd443`, `ports/_shared/sdk/11cd443/crates/horizon-mod-vocab/src/`)

| Route | Verdict |
|---|---|
| `Messages::console_log(mod_id, level, line)` (`host/services.rs:287-298`; types `command/console.rs:7-27`) | **Present — chosen.** Server console + log, Info/Warn/Error, host-prefixed `[mod_id] ` (`services.rs:277-279`), one call = one line. World-phase only (`services.rs:21`; `world/phase.rs:267-288`). |
| `Messages::broadcast(Text)` (`host/services.rs:269-275`) | Present, but player chat + log, not a log diagnostic. Not used. |
| `PlayerRef::tell` (`host/players.rs:697`) | Present, per-player; boot lines fire before anyone joins (`hooks/server_started.rs:6-9`). Not used. |
| `ClientHost::send_chat` (`host/network.rs:53`) | Client-side send-as-player. Wrong side. Not used. |
| `log` crate (0.1.0's route) | Unavailable: R9 allows only the `horizon-mod-api` dependency. |

Phase shape: `config_loading` runs in `ModPhase::Config`
(`crates/horizon-client/src/game/modding/native_configs.rs:308-316` at the pin), where
World-only `console_log` may not run, so `config_loaded` **queues** its line and
`server_started` / `level_tick_post` drain the queue (then emit in World phase). A config
reload during play therefore logs at the next level pass.

### Line formats (host adds `[moredragoneggs] `; adaptations recorded)

| Moment | Line | 0.1.0 source / adaptation |
|---|---|---|
| Config read | `config moredragoneggs.conf (spawn_head={true\|false})` | `config {path} (spawn_head={})` — `<file>` is the SDK's registered name (`game.rs:284-286`), not a full path |
| World open | `world opened (state: None)` / `(state: Some(n))` | `world {path} (state: {:?})` — `server_started` names no path, so `world opened` marks the moment |
| Every kill | `dragon kill kills={n}` + `: egg at [x, y, z]` / `: dragon head at [x, y, z] facing {dir}` | Egg line `dragon kill {n}: egg at {top:?}` + separate head line; extended to **every** kill (0.1.0 logged nothing on a first kill with `spawn_head=false`) so the counter is always observable |

Rules as unit tests (5 new, 26 total): resolved `spawn_head` false/true in the config line;
`None`/`Some(2)` in the world line; kills=1 bare, kills=2 egg, kills=1 head, kills=2 egg+head;
another mod's config queues nothing and changes nothing; our config read queues exactly one
line exactly once. Red first: the stubs did not compile (`ConfigFile` is non-exhaustive,
`game.rs:279` — tests now call `Core::config_seen`, the fields `config_loaded` forwards) and
returned empty lines (`sdk-test-red.log`, EXIT:101) → green 26/26 (`sdk-test.log`, EXIT:0).

Glue only: `Core.pending`, `config_seen`, `new_world(host)` reading the stored counter,
`Plan.line` from `kill_log_line(after_kill(count), egg_cell, head)` (a kill now always returns
a plan, even with no egg/head to write; a podium read failure still returns none, as before),
`place()` returning the line, `emit()` calling `console_log` per line. `src/runtime.rs`
byte-identical (sha256 `4e4c896c…5c2f59`, packed and on disk).

### Ladder at 11cd443 (slot-leased, `BUILD_LOCAL=1` for the SDK-local steps, `CARGO_INCREMENTAL=0`)

| Step | Result |
|---|---|
| `cargo test --offline` | **26 passed**, 0 failed (`sdk-test.log`, EXIT:0) |
| `cargo clippy --all-targets --offline -- -D warnings` + `cargo fmt --check` | exit 0 (`sdk-fmt-clippy-test.log`) |
| `rm -f Cargo.lock && cargo horizon-mod build` ×2 | byte-identical (`sdk-build.log`, CMP-IDENTICAL); no `Cargo.lock` packed (9 entries) |
| `cargo horizon-mod check` | `moredragoneggs 0.2.2 (native-mod, format native-1/11cd4438…/e59da909…, for 26.3)`, **20,587 B**, sha256 `6ea116ebfed40481394fa9d72cef9f551d08cad082461d65bd1868256f46e5eb`, CHECK-EXIT:0 (`sdk-check-fits.log`) |
| `cargo horizon-mod fits … --build 11cd4438…` (`HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | `11cd443  made for`, FITS-EXIT:0 |
| `verify-sdk-package` | 1/1 verified (`verify-sdk-package.log`) |

Package: `moredragoneggs.hmod` — **20,587 B**, sha256
`6ea116ebfed40481394fa9d72cef9f551d08cad082461d65bd1868256f46e5eb`, 9 entries, reproducible.
Publishable: yes, subject to maintainer approval (MIT, rank 0; local-only until approved, §8).
This slice publishes nothing (the orchestrator appends 0.2.2 to PR #1975).

### In-game legs (launcher-built game, `build-slot.sh e2e`, `--headless` — parsed log lines, no screenshot)

| Leg (log) | Parsed verdicts |
|---|---|
| MODE=default + CONTROL (`e2e-default-logger.log`) **PASS + EXIT:0** | Boot: `[13:34:34] [Server thread/INFO]: [moredragoneggs] config moredragoneggs.conf (spawn_head=false)` (log line 15), `[moredragoneggs] world opened (state: None)` (line 16); a reload re-logs the config line. No-kill pass: `0 kill lines with the dragon present`. Kill 1: `[moredragoneggs] dragon kill kills=1`. Kill 2 (natural): `[moredragoneggs] dragon kill kills=2: egg at [0, 67, 0]` — log lines kills=1 at 28, kills=2 at 89 (in order). Kill 3 (reset): 3 kill lines total. CONTROL: unmodified game, `control log: 0 [moredragoneggs] lines`, no second egg. |
| MODE=head (`e2e-head-logger.log`) **PASS + EXIT:0** | Boot config `spawn_head=true` after the placement reload; kill 1: `dragon kill kills=1: dragon head at [0, 65, 1] facing south`; kill 2: `dragon kill kills=2: egg at [0, 66, 0], dragon head at [0, 65, 1] facing south` (lines 27 < 90); kill 3: fresh head, 3 kill lines. |
| SELFTEST=1 (`e2e-default-selftest-logger.log`) **FAIL + EXIT:1** | `FAIL: SELFTEST: the kills=2 line appeared as it should, so the inverted kill-count assertion fails here` — the scenario can fail on the **line**, not only on the egg. |

Harness note (first combined run, kept as `e2e-*-attempt-bootcount.log`): the no-kill-silence
assertion failed on `kill_lines` echoing `0\n0` (`grep -c` exits 1 on no match, so `|| echo 0`
doubled it); the game logs themselves held 0 kill lines. Fixed in `tools/e2e.sh::kill_lines`
(`|| true`), assertions unchanged, all legs then green above.

### Changelog (0.2.2, for the submission PR)

> **Logger restored at SDK `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`.** The 0.1.0 diagnostics
> return through `Messages::console_log`: config read (`config moredragoneggs.conf
> (spawn_head=…)`), world open (`world opened (state: …)`), and every kill counted
> (`dragon kill kills=1`, then `kills=2: egg at […], dragon head at […] facing south` in head
> mode), each prefixed `[moredragoneggs] ` in the server log. Config lines queue outside the
> World phase and drain at `server_started`/`level_tick_post`. Proven in game on a
> launcher-built game in both modes and both kill paths, with a silent no-kill pass, an
> inverted SELFTEST (FAIL/EXIT:1), and a CONTROL game whose log holds no mod line.
> `src/runtime.rs` byte-identical; 26 unit tests. Local-only until maintainer approval.

## Warn lines (0.2.3, 2026-12-11)

The two silent-failure gaps closed at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`**: a
refused placement and a failed counter write now warn at WARN level through the logger route
proven in 0.2.2. Evidence: `../_shared/evidence/moredragoneggs/warnlines/` (`sdk-test-red.log`,
`sdk-fmt-clippy-test.log`, `sdk-build-check-fits.log`, `launcher-build.log`, `e2e-*.log`,
`legs-combined.log`, `verify-sdk-package.log`).

### Census (silent paths at slice start, pre-change line numbers)

| Path | Where (0.2.2 support.rs) | 0.1.0 warn recovered (retired support.rs) |
|---|---|---|
| Egg placement result dropped | `:194` `let _ = level.set_block(...)` (egg) | `:316` `could not place {name} at {pos:?}` on a refused `native_set_block` |
| Head placement result dropped | `:199` `let _ = level.set_block(...)` (head) | same `:316` line (head goes through the same `place`) |
| Missing block state skips silently | `:192` / `:198` `if let Some(state) = block_state_id(...)` gates | `:312` `no block state {name} {properties:?}` — folded into the could-not-place line in 0.2.3 (the placement did not land) |
| Counter write result dropped (seed) | `:151` `write_store(host, count)` → `:320-322` `let _ = …write(...)` | `:204` `write {path}: {error}` from `save` |
| Counter write result dropped (kill) | `:171` `write_store(host, after)` → same `:320-322` | same `:204` line |
| Config write warn (0.1.0 only) | n/a — the SDK writes the registered config itself | `:70` `could not write {path}` — no SDK counterpart to restore |

Route confirmed at pin `11cd443`: `ConsoleLevel::Warn` exists (`command/console.rs:10-11`,
Info/Warn/Error), `Messages::console_log(mod_id, level, line)`
(`host/services.rs:287-298`) prefixes `[moredragoneggs] ` and writes one line to the server
log — for Warn, the log shows `[Server thread/WARN]: [moredragoneggs] …` (parsed below).
`LevelRef::set_block` returns `Result<bool, LevelWriteError>` (`Ok(false)` = vanilla refused,
e.g. unloaded/out-of-height; the pin's `native_level_write_position`,
`native_entity_refs.rs:802-814`); `ConfigFiles::write` returns
`Result<(), ConfigFileError>` whose `Display` is the host's own text
(`content/config_files.rs:190-206`).

### Formats and wiring (glue only; runtime.rs untouched)

- `place_warn_line(name, pos, placed) -> Option<String>`: `could not place {name} at {pos:?}`
  (`minecraft:dragon_egg` / `minecraft:dragon_wall_head`, the bare names 0.1.0's `place`
  printed), `None` when the placement landed. `place()` now computes `placed` as
  `block_state_id` present **and** `set_block == Ok(true)`, so a missing state, an `Err` and
  vanilla's `Ok(false)` all warn; it returns `(kill_line, warns)`.
- `write_warn_line(path, error) -> Option<String>`: `could not write {path}: {error}` — 0.1.0's
  `write {path}: {error}` (`:204`) read with the `could not write` wording of its config
  line (`:70`); `{path}` is the SDK's checked relative path (`state.tsv`), not a full
  filesystem path, as with the 0.2.2 config-line adaptation. `write_store()` returns the
  warn line (`None` on a clean write); both callers (seed, kill) queue it in
  `Core.pending_warns` and carry on — a failed write never blocks the kill's placements.
- `emit(host, level, lines)` takes the `ConsoleLevel`; `level_tick_post` emits pending info,
  then the queued write warns (0.1.0 logged the write warn from `save`, before the kill
  line), then the placement warns, then the kill line. `server_started` still emits info only.
- Unit rules (2 new, **28 total**): could-not-place for egg and head with name+pos and `None`
  when placed; could-not-write with path+error and `None` on a clean write. Red first:
  unresolved imports, EXIT:101 (`sdk-test-red.log`) → green 28/28 (`sdk-fmt-clippy-test.log`,
  EXIT:0; `cargo fmt` + clippy `-D warnings` clean in the same lease).

### Ladder at 11cd443 (slot-leased, `BUILD_LOCAL=1` for every SDK-local step, `CARGO_INCREMENTAL=0`)

| Step | Result |
|---|---|
| `cargo test --offline` | **28 passed**, 0 failed (`sdk-fmt-clippy-test.log`, LADDER-EXIT:0) |
| `cargo clippy --all-targets --offline -- -D warnings` + `cargo fmt --check` | exit 0, same log |
| `rm -f Cargo.lock && cargo horizon-mod build` ×2 | byte-identical (`sdk-build-check-fits.log`, CMP-IDENTICAL); 9 entries, no packed Cargo.lock |
| `cargo horizon-mod check` | `moredragoneggs 0.2.3 (native-mod, format native-1/11cd4438…/e59da909…, for 26.3)`, **21,560 B**, sha256 `736db39c6617225afa6ea256f2564a0ccf3ca40093c63854bd3f284ae156e5f5`, CHECK-EXIT:0 |
| `cargo horizon-mod fits … --build 11cd4438…` (`HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | `11cd443  made for`, FITS-EXIT:0 |
| `verify-sdk-package` | 1/1 verified (`verify-sdk-package.log`, EXIT:0) |

Package: `moredragoneggs.hmod` — **21,560 B**, sha256
`736db39c6617225afa6ea256f2564a0ccf3ca40093c63854bd3f284ae156e5f5`, 9 entries, reproducible.
Publishable: yes, subject to maintainer approval (MIT, rank 0; local-only until approved, §8).
This slice publishes nothing (the orchestrator appends 0.2.3 to PR #1975). `src/runtime.rs`
byte-identical (sha256 `4e4c896c…5c2f59`, packed and on disk).

### In-game legs (launcher-built game, `build-slot.sh e2e`, `--headless` — parsed log lines, no screenshot)

The harness chmods the discovered `horizon-mod-data/moredragoneggs/` dir **555** after kill 1,
so kill 2's counter write fails; it restores **755** before kill 3's reset.

| Leg (log) | Parsed verdicts |
|---|---|
| MODE=default + CONTROL (`e2e-default-warnlines.log`) **PASS + EXIT:0** | Kill 2 (natural): state dir `dr-xr-xr-x …/horizon-mod-data/moredragoneggs`; warn line verbatim `[14:20:41] [Server thread/WARN]: [moredragoneggs] could not write state.tsv: Permission denied (os error 13)`; on-disk counter stays `kills\t1`; egg still lands (`egg after kill 2: 67`, kill line `kills=2: egg at [0, 67, 0]` at log line 87 after kills=1 at 28); exactly 1 could-not-write line, 0 could-not-place lines. Kill 3 after restore: clean — no new warn line (still 1), kill lines = 3, clean write lands `kills\t1`. CONTROL: `control log: 0 [moredragoneggs] lines`, no second-kill egg. |
| MODE=head (`e2e-head-warnlines.log`) **PASS + EXIT:0** | Same refused write: `[14:23:21] [Server thread/WARN]: [moredragoneggs] could not write state.tsv: Permission denied (os error 13)`; egg at 66 **and** head land (`kills=2: egg at [0, 66, 0], dragon head at [0, 65, 1] facing south`, `ctl block` readback `facing=south,powered=false`); kill 3 clean (still 1 warn line, 0 place lines). |
| SELFTEST=1 (`e2e-default-selftest-warnlines.log`) **FAIL + EXIT:1** | `FAIL: SELFTEST: the could-not-write warn line appeared as it should, so the inverted warn-line assertion fails here` — the scenario can fail on the **warn line**, not only on the egg. |

**Placement-failure leg: not forced, unit-proved.** No deterministic headless trigger exists
in this harness: a refusal needs an unloaded chunk, an out-of-height cell, a stale/wrong-level
handle or an unchanged block (`native_entity_refs.rs:802-814`), but the plan's own reads
(podium heightmap, head-cell scan) resolve in the same pass immediately before the write — any
manipulation that unloads/moves the podium defeats those reads first, and the podium cells are
in-height by construction. The could-not-place format and its clean-path (`None`) are therefore
unit-proved, and both default/head legs assert 0 could-not-place lines on landed placements.
Coverage: refused counter write `tested` (both modes, WARN parsed); clean counter write
`tested` (kill 3 both modes + every boot/seed write); refused placement `unit-proved`
(`place_warn_line`), in-game `blocked(no deterministic headless set_block-refusal trigger)`.

### Changelog (0.2.3, for the submission PR)

> **Silent failures now warn at SDK `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`.** A refused
> egg/head placement logs `[moredragoneggs] could not place {name} at {pos}` and a failed
> `state.tsv` counter write logs `[moredragoneggs] could not write state.tsv: {error}`, both
> at WARN level through `Messages::console_log` (0.1.0 shapes restored); clean writes and
> landed placements emit nothing. Proven in game: with the state dir read-only, kill 2 logs
> the parsed `could not write state.tsv: Permission denied (os error 13)` WARN line while
> its egg (and head, in head mode) still land and the on-disk counter stays at 1; after
> restoring writability the next kill logs clean. SELFTEST inverts the warn assertion
> (FAIL/EXIT:1); the placement format is unit-proved (no deterministic headless refusal
> trigger). `src/runtime.rs` byte-identical; 28 unit tests. Local-only until maintainer approval.

## Warn lines 2 (0.2.4, 2026-12-11)

The last two 0.1.0 warn lines restored at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`**:
a podium height that cannot be read and a head search with no air cell now warn at WARN
level through the logger route proven in 0.2.2. Evidence:
`../_shared/evidence/moredragoneggs/warnlines2/` (`sdk-test-red.log`,
`sdk-fmt-clippy-test.log`, `sdk-build-check-fits.log`, `launcher-build.log`, `e2e-*.log`
including the `e2e-head-warnlines2-attempt-*.log` attempts below, `legs-*.log`,
`verify-sdk-package.log`).

### Census (silent paths at slice start, 0.2.3 support.rs line numbers)

| Path | Where (0.2.3) | 0.1.0 warn recovered (retired support.rs) |
|---|---|---|
| Podium height unanswered | `kill()` `:178` `let top = podium_top(host, dimension)?;` — `?` dropped the whole kill plan silently | `:178-181` `log::warn!("[moredragoneggs] no podium floor at 0,0")` then return |
| `podium_top` internals | `:262-268` `.ok()?` (surface_heights error) and `.flatten()?` (no height for (0,0)) | same `:179` line (both failures take it) |
| Head search finds no air cell | `head_spot` glue `:272-287` returned `runtime::head_spot(...)` (`:286`); `kill()` used `None` silently | `:273` `log::warn!("[moredragoneggs] no air cell for the dragon head around {base:?}")` |

Route confirmed at pin `11cd443`: `Messages::console_log(mod_id, ConsoleLevel::Warn, line)`
prefixes `[moredragoneggs] ` (as in 0.2.2/0.2.3); `Core.pending_warns` drains in
`level_tick_post` in the same pass — including a pass where `kill()` returns `None` after a
podium failure, because `lib.rs` takes the queue unconditionally after `pass()`.

### Formats and wiring (glue only; runtime.rs untouched)

- `podium_warn_line(top: Option<[i32; 3]>) -> Option<String>`: `no podium floor at 0,0`
  verbatim for `None`, `None` for a resolved top. `kill()` now computes the top, queues the
  warn, then `top?` — the counter write before it still lands (as in 0.1.0, which saved
  before the podium read), and no egg/head/kill line follows, as in 0.1.0.
- `head_air_warn_line(base, spot) -> Option<String>`: `no air cell for the dragon head
  around {base:?}` verbatim for a `None` spot, `None` for a found cell. The glue
  `head_spot` now returns `(base, spot)` so the warn names the podium's bedrock base;
  `kill()` queues the warn only in the `spawn_head` branch and places nothing.
- Unit rules (2 new, **30 total**): podium `None` → line / `Some` → none; head `None` →
  line around `[0, 65, 0]` / found cell → none. Red first: unresolved imports EXIT:101
  (`sdk-test-red.log`) → green 30/30 (`sdk-fmt-clippy-test.log`, EXIT:0; `cargo fmt` +
  clippy `-D warnings` clean — one fmt rewrap of the new `then` chain was needed and is in
  that log's first attempt). Version bumped 0.2.3 → **0.2.4** (`horizon-mod.toml`,
  `Cargo.toml`).

### Ladder at 11cd443 (slot-leased, `BUILD_LOCAL=1` for every SDK-local step, `CARGO_INCREMENTAL=0`)

| Step | Result |
|---|---|
| `cargo test --offline` | **30 passed**, 0 failed (`sdk-fmt-clippy-test.log`, LADDER EXIT:0) |
| `cargo clippy --all-targets --offline -- -D warnings` + `cargo fmt --check` | exit 0, same log |
| `rm -f Cargo.lock && cargo horizon-mod build` ×2 | byte-identical (`sdk-build-check-fits.log`, CMP-IDENTICAL); 9 entries, no packed Cargo.lock |
| `cargo horizon-mod check` | `moredragoneggs 0.2.4 (native-mod, format native-1/11cd4438…/e59da909…, for 26.3)`, **21,962 B**, sha256 `d61456a99fd7cfbcf1cfcd301edae5a4ec7afb44008f0bb17a5ea9e56447da3f`, CHECK-EXIT:0 |
| `cargo horizon-mod fits … --build 11cd4438…` (`HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | `11cd443  made for`, FITS-EXIT:0 |
| `verify-sdk-package` | 1/1 verified (`verify-sdk-package.log`, EXIT:0); `src/runtime.rs` byte-identical packed and on disk (`4e4c896c…5c2f59`) |

Package: `moredragoneggs.hmod` — **21,962 B**, sha256
`d61456a99fd7cfbcf1cfcd301edae5a4ec7afb44008f0bb17a5ea9e56447da3f`, 9 entries, reproducible.
Publishable: yes, subject to maintainer approval (MIT, rank 0; local-only until approved, §8).
This slice publishes nothing (the orchestrator appends 0.2.4 to PR #1975).

### In-game legs (launcher-built game, `build-slot.sh e2e`, `--headless` — parsed log lines, no screenshot)

**Why the no-air-cell leg rides a summoned dragon (measured, three attempts).** Filling all
four candidate cells with stone before a genuine fight kill does **not** reach the planner:
the engine's `dragon_killed` (`mobs/dragon.rs:3159`) calls `activate_exit_portal` →
`place_podium` (`world/end.rs:937-965`), which rewrites every podium-side cell — air above
the portal level, bedrock/end_portal at it — on **every** fight kill, before this mod's next
pass plans the head. Attempts kept: fill-before-respawn (`e2e-head-warnlines2-attempt-
stonefill.log`, readback raced the tick), fill-after-respawn on the natural path
(`…-attempt-fill-before-respawn.log` / `…-attempt-fill-after-respawn-natural.log`, stones
verified by readback, head still placed), and fill-then-/kill with a NoAI freeze
(`…-attempt-kill4-fightdragon.log`, same outcome; the fight dragon already carries
`NoAI:1b` — "Nothing changed"). The leg therefore uses a **summoned** dragon, whose removal
runs no `dragon_killed` (the engine ends the fight only for its own dragon) — the recorded
summoned-dragon deviation, named in the harness. Kills 1–3 keep the genuine fight proofs.

| Leg (log) | Parsed verdicts |
|---|---|
| MODE=default + CONTROL (`e2e-default-warnlines2.log`) **PASS + EXIT:0** | Kill 2's refused write warns (`[16:13:12] [Server thread/WARN]: [moredragoneggs] could not write state.tsv: Permission denied (os error 13)`), egg lands; 0 no-air-cell and 0 no-podium-floor lines in every phase (kills 1–3 asserted). CONTROL: `control log: 0 [moredragoneggs] lines`, no second-kill egg. |
| MODE=head (`e2e-head-warnlines2.log`) **PASS + EXIT:0** | Kills 1–3 as before (fresh south head each, 0 no-air-cell/podium lines). Kill 4 (summoned, frozen, four cells stone-verified): `[16:10:57] [Server thread/WARN]: [moredragoneggs] no air cell for the dragon head around [0, 65, 0]`; egg lands (`egg after kill 4: 66`, last kills=2 line `dragon kill kills=2: egg at [0, 66, 0]`), 0 heads, state `kills\t2`, exactly 1 no-air-cell line, still 1 could-not-write line, 0 place/podium lines. |
| SELFTEST=1 (`e2e-default-selftest-warnlines2.log`) **FAIL + EXIT:1** | `FAIL: SELFTEST: the could-not-write warn line appeared as it should, so the inverted warn-line assertion fails here`. |

**Podium-floor leg: unit-proved.** No deterministic trigger was found: `podium_top` fails
only when `surface_heights` errors or answers no height for (0,0), but the kill pass that
reads it requires a watching player in a loaded End arena, where the podium column is in
height by construction; unloading (0,0) defeats the dragon observation first. The format
and clean-path `None` are unit-proved (`podium_warn_line`), and both legs assert 0
podium-floor lines on resolved podiums. Coverage: no-air-cell head search `tested` in game
(WARN parsed, summoned path stated); podium height failure `unit-proved`, in-game
`blocked(no deterministic surface_heights-failure trigger at this pin)`.

### Changelog (0.2.4, for the submission PR)

> **The last two 0.1.0 warn lines restored at SDK `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`.**
> A podium height that cannot be read logs `[moredragoneggs] no podium floor at 0,0` and a
> head search with no air cell logs `[moredragoneggs] no air cell for the dragon head around
> […]`, both at WARN level through `Messages::console_log`; clean paths emit nothing. Proven
> in game in head mode: with all four head-candidate cells stone-filled, kill 4 logs the
> parsed no-air-cell WARN line around `[0, 65, 0]` while its egg still lands and no head is
> placed (a summoned dragon — the engine regenerates the podium cells on every genuine
> fight kill, measured in three attempts kept as evidence). The podium-floor format is
> unit-proved (no deterministic in-game trigger). `src/runtime.rs` byte-identical; 30 unit
> tests. Local-only until maintainer approval.

## Fight-only trigger (0.2.5, 2026-12-15)

The standing blocked row from [Gaps](#gaps) re-checked at the current pin
`7ec3f5b46c2cd06bff377e8080bffef3e7edff19` (gate log:
`../_shared/evidence/moredragoneggs-nextslice/gate.log`). Evidence:
`../_shared/evidence/moredragoneggs-nextslice/` (gate, red/green, ladder,
launcher build, local head legs) and
`../_shared/evidence/github-actions-probes/moredragoneggs/` (hosted logs,
run 49516761726) plus `../_shared/evidence/moredragoneggs-pipeline/20261215-113857/`.

### Gate verdicts (per part, at 7ec3f5b)

| Part | Verdict |
|---|---|
| `DragonRef` fight-dragon predicate | **Absent.** SDK methods are `phase`, `alive_crystals`, `previously_killed`, `set_phase` only (`sdk/7ec3f5b/.../mod_api_generated_host.rs:484-496`); the pin answers the fight for *any* dragon in the End (`native_dragon_refs.rs:54-72`), no uuid comparison exposed. `blocked(no DragonRef fight-dragon predicate)` stands as stated. |
| Equivalent fight-only trigger | **Present.** `dragon_fight_won` (`hooks/dragon_fight_won.rs:5-17`) is asked inside `dragon_killed` on every win (`dragon.rs:3317-3340`, `won_before = fight.previously_killed`), i.e. upstream's exact `setDragonKilled` injection point, fight dragon only: a summoned dragon's removal never enters `dragon_killed` (`is_fight_dragon` uuid compare, `dragon.rs:4926`). The pin's own test codifies it for this mod (`egg_tests.rs:33-79`: "Places an egg on every later win, as More Dragon Eggs does"). It also existed at `11cd443`; the port's earlier "no dragon-death hook" note looked at `living_death`/`mob_killed`/`dragon_egg_form` and missed the replace hook. |
| Recut | Required: the manifest still named frozen `11cd443`; this slice proves at `7ec3f5b`. `horizon` → `7ec3f5b…`, version → **0.2.5** (unused on registry main per GitLab API: only `0.2.0` there). |
| Gates at gate | `licence-gate` EXIT:0 (MIT, dispatchable); `dispatch-gate` EXIT:0 (ours on main → Update route). Queue first: local slots 4/5 running, 0 waiting; compile steps forwarded. |

### Design (glue only; runtime.rs untouched, byte-identical `4e4c896c…5c2f59`)

- `dragon_fight_won` (answer `None`, engine egg forms unchanged) queues the win
  (`Core::note_fight_won`); the next End `level_tick_post` pass drains it
  (`take_fight_won`, exactly once) and runs the unchanged kill planning
  (counter re-read, egg rule, head, logs, warns). Presence observation remains
  only for the counter seed (`Edge::Seed`); `Edge::Killed` and the
  disappearance edge are gone — a dragon leaving is no longer a kill signal.
- The player-in-level guard on the old edge goes with it: upstream's mixin
  fires in `setDragonKilled` regardless of who watches, and now so does the
  count. (No in-game case distinguishes the two here: `dragon_killed` itself
  only runs while the fight ticks.)
- Tests: 3 disappearance-edge tests replaced by leaves-is-not-a-kill +
  respawn-arms-nothing + fight-win-queues-exactly-one (**29 total**, red
  EXIT:101 forwarded → green 29/29).

### Ladder at 7ec3f5b (forwarded first, bare PATH)

| Step | Result |
|---|---|
| `cargo test --offline` | **29 passed**, 0 failed (`sdk-test.log`, EXIT:0; red `sdk-test-red.log` EXIT:101) |
| clippy `-D warnings` + `fmt --check` | exit 0 (pipeline `02-clippy.log`/`03-fmt.log`) |
| `rm -f Cargo.lock && cargo horizon-mod build` ×2 | byte-identical (`sdk-build.log`, `sdk-build-second.log`, CMP-IDENTICAL), 9 entries |
| `cargo horizon-mod check` | `moredragoneggs 0.2.5 (native-mod, format native-1/7ec3f5b…/e59da909…, for 26.3)`, **22,808 B**, sha256 `e292c0dbf02c5247eae993eb8b213ac45ad8bdfe184a466648a7e92cb2cce2eb`, CHECK_EXIT:0 |
| `cargo horizon-mod fits … --build 7ec3f5b…` | `7ec3f5b  made for`, FITS_EXIT:0 |
| `verify-sdk-package` | 1/1 verified, EXIT:0 (`runtime.rs` byte-identical packed and on disk) |
| pipeline | `moredragoneggs-pipeline/20261215-113857`: unit/clippy/fmt/build×2/check remote PASS; its fits/verify FAILs there are the stale port-root 0.2.4 package (pipeline does not copy its build to the root) — superseded by the explicit build+copy above, both then EXIT:0 |

Package: `moredragoneggs.hmod` — **22,808 B**, sha256
`e292c0dbf02c5247eae993eb8b213ac45ad8bdfe184a466648a7e92cb2cce2eb`, 9 entries,
reproducible. Publishable: yes, subject to maintainer approval (MIT, rank 0;
local-only until approved, §8). This slice publishes nothing.

### In-game legs at 7ec3f5b

**GH acceptance leg (Tier G, first attempt):** author repo
`AdLf0208/more_dragon_eggs` (registry `source`), branch
`test/github-actions-moredragoneggs` @ `ce99c1a` carrying the exact slice
bytes (adaptation diff vs the port tree: only `.github/workflows/test-pipeline.yml`
from the canonical template with `MOD_ID=moredragoneggs`,
`RUN_SELFTEST=true`, branch trigger — plus branch `.gitignore`; source,
manifests and `tools/e2e.sh` byte-identical to the port). Push-triggered run
**49516761726 completed success** (observation initially blocked by a GitHub
Actions API secondary rate limit; logs downloaded and mirrored afterwards).
Released launcher 0.2.110 `native-build` EXIT:0 **direct** (no pin-built
retry log). Hosted ladder: unit 29/29 EXIT:0, clippy EXIT:0, fmt EXIT:0.
Hosted e2e MODE=default + CONTROL_GAME: **PASS + EXIT:0** — boot lines,
kill 1 vanilla egg/count 1, **summoned leg: state stays `kills\t1`, no egg,
still 1 kill line**, kill 2 natural egg at 67 above the stone marker with the
refused-write WARN parsed, kill 3 clean no-egg, control no second egg and
0 mod log lines. SELFTEST=1 **FAIL + EXIT:1** at the summoned inversion
(`SELFTEST: the summoned dragon was correctly ignored …`).

**Local head leg** (the template runs one mode; head mode is the remaining
leg, run on the released-launcher local export, leased, `--headless` — no
rendered output, no visual claim): attempt 1 FAIL + EXIT:1 at the kill-3
respawn ritual (`the dragon did not respawn after the ritual (post 3)`,
harness flake, kept as `e2e-head-local-attempt1.log`); attempt 2
**PASS + EXIT:0** (`e2e-head-local.log`): fresh south head on kills 1–3
(`/kill` and natural alike, readback `facing=south,powered=false`), kill 2
egg+head with the refused-write WARN, kill 3 clean, **kill 4 summoned with
all four candidate cells stone: state stays `kills\t1`, no egg, 0 heads,
0 no-air-cell lines, still 3 kill lines**; control PASS in the same run.

Coverage changes: summoned-dragon deviation `tested` closed in both modes
(GH default, local head). The 0.2.4 no-air-cell in-game leg is **retired**:
it rode the summoned deviation, and on a genuine fight kill `place_podium`
rewrites the candidate cells inside `dragon_killed` before any pass, so the
warn is now `unit-proved` with in-game
`blocked(no genuine-fight trigger at this pin)` (format unchanged,
`head_air_warn_line`). Podium-floor warn unchanged: unit-proved,
`blocked(no deterministic surface_heights-failure trigger)`.

`check-e2e-logs.py --strict` EXIT:0 and `check-slice.py --strict` EXIT:0
(the e2e-log gate's glob covers `evidence/moredragoneggs/`; this slice's
logs live in `evidence/moredragoneggs-nextslice/` and the GH probes dir and
were quoted from there directly).

### Changelog (0.2.5, for the submission PR)

> **Fight-only kill trigger at SDK `7ec3f5b46c2cd06bff377e8080bffef3e7edff19`.**
> The kill signal is now `dragon_fight_won` — asked inside the engine's
> `dragon_killed` on every fight win, fight dragon only — queued by the hook
> and counted at the next End pass. A summoned dragon no longer counts as a
> kill (the recorded deviation): with the counter at 1 its removal leaves the
> state at `kills=1`, places no egg and emits no kill line, proven in game in
> both modes (hosted default run 49516761726 PASS + EXIT:0 with inverted
> SELFTEST EXIT:1; local head PASS + EXIT:0). No `DragonRef` fight-dragon
> predicate exists at this pin either; the hook is the equivalent trigger.
> The 0.2.4 no-air-cell in-game leg rode the summoned deviation and is
> retired to unit-proved (no genuine-fight trigger: `place_podium` rewrites
> the candidate cells inside `dragon_killed`). `src/runtime.rs`
> byte-identical; 29 unit tests. Local-only until maintainer approval.

## Next slice

Re-check the two `blocked(no deterministic trigger)` warn rows at the next pin
before other work (slice rule): the podium-floor warn
(`blocked(no deterministic surface_heights-failure trigger at this pin)`) and
the no-air-cell warn (`blocked(no genuine-fight trigger at this pin)` — the
engine's `place_podium` inside `dragon_killed` rewrites all four head-candidate
cells before any End pass plans the head). Grep the next pin's
`surface_heights` failure modes and `place_podium`/`dragon_killed` order; if a
deterministic in-game trigger appears for either (e.g. a height query that can
fail on a loaded podium, or head planning that runs before the podium rewrite),
prove that warn in game in MODE=default (podium) / MODE=head (no-air-cell)
with the parsed WARN line plus the counter/egg outcome, SELFTEST-inverted.
Tier `logic`, no new hooks expected. If neither trigger exists at the next
pin, record the re-check and keep both rows unit-proved. (The config-reload
row needs nothing: it is the SDK's documented one-second file poll.)

## Skills / references used

- Superpowers (0.2.0 migration): `using-superpowers` (gate), `brainstorming` (choosing the kill edge
  before writing it), `writing-plans` (the slice order: move → carry → red → green → ladder),
  `test-driven-development` (the red `todo!()` run above), `systematic-debugging` (reading
  `dragon.rs` to find where `setDragonKilled` actually runs on both kill paths),
  `verification-before-completion` (every claim in this file is a quoted command and its output).
- Superpowers (0.2.1 recut): `using-superpowers`, `writing-plans`, `test-driven-development`
  (no Rust change, so no red-green cycle was needed; the harness changes were driven by the
  failing legs above), `systematic-debugging` (the `/damage` counts rule, the config root, and
  the state-file path, each traced from a failing leg), `verification-before-completion`
  (both gates re-run exit 0 before recording).
- Beautiful Rust (0.2.0 migration): `rust-best-practices` (expressive types: `Edge`/`Fight` instead
  of booleans, `Option` for "the fight cannot answer", a small `Plan` resolved under the lock; no
  `unwrap` in glue; `cargo fmt --check` + `clippy -D warnings`), `rust-port` (reading the Java
  behaviour rather than its structure). The recut changed no Rust, so `rust-best-practices` was
  loaded and applied to re-verifying the untouched ladder only.
- Superpowers (0.2.2 logger): `using-superpowers`, `writing-plans`, `test-driven-development`
  (red stubs → the `config_seen` compile fix → 26 green), `systematic-debugging` (the Config-phase
  queue design from the pin's phase test; the harness `grep -c` double-zero), 
  `verification-before-completion` (both gates re-run exit 0 before recording).
- Beautiful Rust (0.2.2 logger): `rust-best-practices` (pure line rules in glue tests, `mem::take`
  drain, no `unwrap`), `rust-review` (route/phase audit before wiring), `rust-port` (0.1.0 line
  formats as the spec, adaptations recorded).
- Superpowers (0.2.3 warnlines): `using-superpowers`, `writing-plans` (census → red → wire →
  ladder → legs order), `test-driven-development` (unresolved-import red EXIT:101 → 28 green),
  `systematic-debugging` (no deterministic headless `set_block`-refusal trigger, traced through
  the pin's `native_level_write_position`), `verification-before-completion` (both gates re-run
  exit 0 before recording).
- Beautiful Rust (0.2.3 warnlines): `rust-best-practices` (pure `Option<String>` warn rules,
  clean-path `None`, `mem::take` drain, no `unwrap`), `rust-review` (silent-path census audit
  before wiring), `rust-port` (0.1.0 warn shapes as the spec, adaptations recorded).
- Superpowers (0.2.4 warnlines2): `using-superpowers`, `writing-plans` (census → red → wire →
  ladder → legs order), `test-driven-development` (unresolved-import red EXIT:101 → 30 green),
  `systematic-debugging` (three stone-fill attempts traced to the pin's unconditional
  `place_podium` in `dragon_killed`; the summoned-dragon leg follows from that root cause),
  `verification-before-completion` (both gates re-run exit 0 before recording).
- Beautiful Rust (0.2.4 warnlines2): `rust-best-practices` (pure `Option<String>` warn rules,
  clean-path `None`, `(base, spot)` tuple instead of a bool, no `unwrap`), `rust-review`
  (podium/head silent-path census audit before wiring), `rust-port` (0.1.0 warn shapes
  `:179`/`:273` verbatim as the spec).

- Superpowers (0.2.5 fight-only trigger): `using-superpowers`, `writing-plans` (gate → red → wire → ladder → legs order), `test-driven-development` (red EXIT:101 → 29 green), `systematic-debugging` (DragonRef-surface census traced to `dragon_fight_won` inside `dragon_killed`; stale port-root package behind the pipeline fits FAIL), `verification-before-completion` (both gates re-run exit 0 before recording).
- Beautiful Rust (0.2.5): `rust-best-practices` (one-line queue flag instead of a bool-param edge, `mem::take` drain, no `unwrap`), `rust-review` (surface audit before wiring).

Skills: superpowers/using-superpowers, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-review, rust-port
