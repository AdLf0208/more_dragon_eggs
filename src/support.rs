//! Game glue for More Dragon Eggs: the config, the per-world kill watch and the two blocks.
//!
//! Upstream injects at the head of `EnderDragonFight.setDragonKilled` (`DragonEggMixin.java:32-38`),
//! where vanilla's `previouslyKilled` flag is still false on the first kill: it places an egg when
//! the flag is true (every kill after the first) and always calls `PlaceDragonHead`.
//!
//! `living_death` never fires for the dragon (its own doc says the dragon's death sequence is
//! separate), and `dragon_egg_form` only reports the *first* egg. The every-win moment is
//! `dragon_fight_won`: the engine asks it inside `dragon_killed` (`setDragonKilled`, the exact
//! upstream injection point) on every fight win, fight dragon only — a summoned dragon's removal
//! never reaches it. The hook only queues the win; the End pass that follows counts the kill and
//! plans the writes, so observations (the counter seed) stay in the level pass. Dragon
//! disappearance alone proves nothing any more: it is also what a summoned dragon or a closing
//! level looks like (0.2.5; before that the disappearance edge was the kill signal, and a
//! summoned dragon counted as a kill — the deviation this replaces).
use mod_api::{
    BlockUpdateFlags, Config, ConfigFile, ConfigKind, ConfigPath, ConsoleLevel, EntityRef,
    Heightmap, Host, LevelRef, PlayerRef, ServerHost,
};

use crate::runtime;

/// The mod's id: the manifest's, the config owner's and the bulk-data folder's.
const ID: &str = "moredragoneggs";
/// The ender dragon's entity type id (`EntityType.ENDER_DRAGON`).
const ENDER_DRAGON: &str = "minecraft:ender_dragon";

/// The whole session state: the config in force and the per-world watch.
#[derive(Default)]
pub struct Core {
    config: runtime::Config,
    fight: Fight,
    /// Diagnostic lines formed outside the World phase (the config read), drained by the next
    /// World-phase hook, which is where `console_log` may run.
    pending: Vec<String>,
    /// Warn lines for a failed counter write, drained like `pending` at the same pass.
    pending_warns: Vec<String>,
    /// A fight win queued by `dragon_fight_won` (outside any level pass), consumed by the next
    /// End pass. A bool, not a count: wins are a tick apart at most, and one pass counts at most
    /// the wins it has not seen — two wins between passes still queue once per pass drain, but
    /// the counter is re-read from the file each kill, and a second win cannot land before the
    /// next pass runs (the dragon must respawn first).
    fight_won: bool,
}

/// What one End pass decides, from the level and the watch.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Edge {
    /// Nothing to do.
    Nothing,
    /// The first sight of this world's dragon: seed the kill counter.
    Seed { previously_killed: bool },
}

/// The per-world watch: whether the kill counter has been seeded for this world. Presence is
/// observed only for that seed; a kill is never inferred from a dragon's disappearance.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Fight {
    seeded: bool,
}

impl Fight {
    /// One End pass, from what the level shows. `previously_killed` is
    /// `EnderDragonFight.hasPreviouslyKilledDragon` for a dragon in the level (`None` without one).
    pub fn observe(&mut self, present: bool, previously_killed: Option<bool>) -> Edge {
        if present && !self.seeded {
            self.seeded = true;
            return Edge::Seed {
                previously_killed: previously_killed.unwrap_or(false),
            };
        }
        Edge::Nothing
    }
}

/// The writes one completed kill makes, resolved while the state lock is held.
pub struct Plan {
    egg: Option<[i32; 3]>,
    head: Option<([i32; 3], &'static str)>,
    /// The kill diagnostic for this kill, emitted after the writes.
    line: String,
}

impl Core {
    /// The config file the game writes when it is missing (`Server` kind: `config/moredragoneggs.conf`,
    /// or a world's `serverconfig/` copy, as NeoForge's `ServerConfig` is read).
    pub fn config_file() -> Config {
        Config::new(
            ID,
            ConfigKind::Server,
            &runtime::format_config(&runtime::Config::default()),
        )
        .file(runtime::CONFIG_FILE)
    }

    /// A registered config was read. Every mod hears every config, so the owner is checked.
    pub fn config_loaded(&mut self, file: &ConfigFile) {
        self.config_seen(&file.mod_id, &file.file, &file.text);
    }

    /// A config read by owner, name and text (the fields [`Self::config_loaded`] forwards) — the
    /// shape the tests can build, since `ConfigFile` is non-exhaustive. Ours queues its
    /// diagnostic; another mod's queues nothing and changes nothing.
    fn config_seen(&mut self, mod_id: &str, file: &str, text: &str) {
        if mod_id != ID {
            return;
        }
        self.config = runtime::parse_config(text);
        self.pending.push(config_log_line(file, &self.config));
    }

    /// A `Server` config was dropped as its server stopped: the next world reads it again.
    pub fn config_unloaded(&mut self, file: &ConfigFile) {
        if file.mod_id == ID {
            self.config = runtime::Config::default();
        }
    }

    /// A world opened: the watch starts over (a new dragon, a new counter), and the world
    /// diagnostic names the counter the save already holds (`None` on a fresh one).
    pub fn new_world(&mut self, host: &dyn ServerHost) {
        self.fight = Fight::default();
        self.pending.push(world_log_line(read_store(host)));
    }

    /// The fight was won (`dragon_fight_won`, inside the engine's `dragon_killed`): queue the
    /// kill for the next End pass. Queuing only — the hook runs inside the game's own
    /// `dragon_killed`, where no level read or write of ours belongs.
    pub fn note_fight_won(&mut self) {
        self.fight_won = true;
    }

    /// Drains the queued fight win: `true` once per win, then `false` until the next one.
    pub fn take_fight_won(&mut self) -> bool {
        std::mem::take(&mut self.fight_won)
    }

    /// One End pass: seed the counter on the first sight of the dragon, and when a fight win is
    /// queued, count it and resolve the writes. Reads only; the caller drops the lock before
    /// [`place`].
    pub fn pass(&mut self, host: &mut dyn ServerHost, level: LevelRef) -> Option<Plan> {
        let dimension = level.dimension().id(&*host)?;
        if dimension != runtime::THE_END {
            return None;
        }
        let players = level.online_players(&*host).unwrap_or_default();
        let (present, previously_killed) = scan(host, level)?;
        if let Edge::Seed { previously_killed } = self.fight.observe(present, previously_killed) {
            let count = read_store(host).unwrap_or_else(|| runtime::adopt(previously_killed));
            if let Some(warn) = write_store(host, count) {
                self.pending_warns.push(warn);
            }
        }
        if self.take_fight_won() {
            self.kill(host, level, &dimension, &players)
        } else {
            None
        }
    }

    /// A kill completed: count it, then plan the egg and, when configured, the wall head.
    fn kill(
        &mut self,
        host: &mut dyn ServerHost,
        level: LevelRef,
        dimension: &str,
        players: &[PlayerRef],
    ) -> Option<Plan> {
        // The file stays the source of truth: it is re-read here, so a counter reset between
        // kills is honoured, and a missing file counts as zero.
        let count = read_store(host).unwrap_or(0);
        let egg = runtime::places_egg(count);
        let after = runtime::after_kill(count);
        if let Some(warn) = write_store(host, after) {
            self.pending_warns.push(warn);
        }
        let top = podium_top(host, dimension);
        if let Some(warn) = podium_warn_line(top) {
            self.pending_warns.push(warn);
        }
        let top = top?;
        let head = if self.config.spawn_head {
            let (base, spot) = head_spot(host, level, players, top);
            if let Some(warn) = head_air_warn_line(base, spot) {
                self.pending_warns.push(warn);
            }
            spot
        } else {
            None
        };
        let egg_cell = egg.then_some(top);
        Some(Plan {
            line: kill_log_line(after, egg_cell, head),
            egg: egg_cell,
            head,
        })
    }
}

/// Writes a resolved plan with `setBlockAndUpdate`'s flags (`UPDATE_ALL`) and returns its
/// diagnostic line plus the warn lines for any placement the level refused (a missing block
/// state, an `Err`, or vanilla's `Ok(false)` for an unloaded/out-of-height cell), for the
/// caller to emit once the writes are done.
pub fn place(host: &mut dyn ServerHost, level: LevelRef, plan: Plan) -> (String, Vec<String>) {
    let flags = BlockUpdateFlags::NEIGHBORS | BlockUpdateFlags::CLIENTS;
    let mut warns = Vec::new();
    if let Some(pos) = plan.egg {
        let placed = host
            .block_state_id(runtime::DRAGON_EGG)
            .is_some_and(|state| {
                matches!(level.set_block(&mut *host, pos, state, flags), Ok(true))
            });
        if let Some(warn) = place_warn_line(runtime::DRAGON_EGG, pos, placed) {
            warns.push(warn);
        }
    }
    if let Some((pos, facing)) = plan.head {
        let name = format!("{}[facing={facing}]", runtime::DRAGON_WALL_HEAD);
        let placed = host.block_state_id(&name).is_some_and(|state| {
            matches!(level.set_block(&mut *host, pos, state, flags), Ok(true))
        });
        if let Some(warn) = place_warn_line(runtime::DRAGON_WALL_HEAD, pos, placed) {
            warns.push(warn);
        }
    }
    (plan.line, warns)
}

/// Writes diagnostic lines to the server console and its log, each prefixed by the host with
/// `[moredragoneggs] ` (`Messages::console_log`). A refusal (none for this mod's id) drops the
/// line; diagnostics never fail the game.
pub fn emit(host: &dyn ServerHost, level: ConsoleLevel, lines: &[String]) {
    for line in lines {
        let _ = host.messages().console_log(ID, level, line);
    }
}

/// Whether a dragon stands in the level, and what the fight remembers about its previous kills.
/// `None` when the level's entity list cannot be read (a stale handle), so a pass never invents a
/// kill from a failed read.
fn scan(host: &dyn ServerHost, level: LevelRef) -> Option<(bool, Option<bool>)> {
    let entities = level.all_entities(host)?;
    let mut present = false;
    let mut previously_killed = None;
    for entity in entities {
        if !is_dragon(host, entity) {
            continue;
        }
        present = true;
        if let Some(flag) = host
            .dragon(entity)
            .and_then(|dragon| dragon.previously_killed(host))
        {
            previously_killed = Some(flag);
        }
    }
    Some((present, previously_killed))
}

fn is_dragon(host: &dyn Host, entity: EntityRef) -> bool {
    entity
        .kind(host)
        .is_some_and(|kind| kind.id(host) == ENDER_DRAGON)
}

/// `getHeightmapPos(MOTION_BLOCKING, EndPodiumFeature.getLocation(origin))`: the engine's own
/// motion-blocking column height at the End's origin (x=z=0), where the podium and the exit portal
/// are, plus nothing (the engine already answers the first free cell above the column).
fn podium_top(host: &mut dyn ServerHost, dimension: &str) -> Option<[i32; 3]> {
    let heights = host
        .surface_heights(dimension, &[(0, 0)], Heightmap::MotionBlocking)
        .ok()?;
    let height = heights.into_iter().next().flatten()?;
    Some([0, height, 0])
}

/// `MoreDragonEggs.PlaceDragonHead`: the nearest player sets the facing, then up to four clockwise
/// tries find an air cell beside the podium's bedrock.
fn head_spot(
    host: &dyn Host,
    level: LevelRef,
    players: &[PlayerRef],
    top: [i32; 3],
) -> ([i32; 3], Option<([i32; 3], &'static str)>) {
    let base = runtime::bedrock_base(top, |pos| {
        block_name(host, level, pos).is_some_and(|name| name == runtime::BEDROCK)
    });
    let (dx, dz) = match nearest_player(host, players, base) {
        Some([x, _, z]) => (x as i32, z as i32),
        None => (0, 0),
    };
    let direction = runtime::facing(dx, dz);
    let spot = runtime::head_spot(base, direction, |pos| cell(host, level, pos));
    (base, spot)
}

/// `Level.getNearestPlayer(base, -1, null)` among the End's players; upstream keeps the horizontal
/// offsets from the podium, which stands at the origin, so the player's block coordinates are them.
fn nearest_player(host: &dyn Host, players: &[PlayerRef], base: [i32; 3]) -> Option<[f64; 3]> {
    let base = [f64::from(base[0]), f64::from(base[1]), f64::from(base[2])];
    let mut best: Option<(f64, [f64; 3])> = None;
    for player in players {
        let Some(position) = player.entity().position(host) else {
            continue;
        };
        let distance = (position[0] - base[0]).powi(2)
            + (position[1] - base[1]).powi(2)
            + (position[2] - base[2]).powi(2);
        if best.is_none_or(|(closest, _)| distance < closest) {
            best = Some((distance, position));
        }
    }
    best.map(|(_, position)| position)
}

/// The block at `pos` in the level's own read, by registry name.
fn block_name(host: &dyn Host, level: LevelRef, pos: [i32; 3]) -> Option<String> {
    level.block(host, pos).map(|block| block.id(host))
}

fn cell(host: &dyn Host, level: LevelRef, pos: [i32; 3]) -> runtime::Cell {
    match block_name(host, level, pos).as_deref() {
        Some(runtime::BEDROCK) => runtime::Cell::Bedrock,
        Some(runtime::AIR) => runtime::Cell::Air,
        _ => runtime::Cell::Other,
    }
}

/// The world's kill counter, `<world>/horizon-mod-data/moredragoneggs/state.tsv`: the SDK's own
/// per-world data folder, so a world's backups carry it.
fn store_path() -> Option<ConfigPath> {
    ConfigPath::new(runtime::STORE_FILE).ok()
}

fn read_store(host: &dyn ServerHost) -> Option<u32> {
    let path = store_path()?;
    let bytes = host.world_data_files().read(&path).ok()?;
    runtime::parse_store(&String::from_utf8_lossy(&bytes))
}

/// Writes the counter and returns its warn line when the write fails (`None` on a clean
/// write): the file is the source of truth, so a failure loses the count on restart but
/// never the kill being counted — the caller queues the line and carries on.
fn write_store(host: &dyn ServerHost, count: u32) -> Option<String> {
    let path = store_path()?;
    let error = host
        .world_data_files()
        .write(&path, runtime::format_store(count).as_bytes())
        .err()
        .map(|error| error.to_string());
    write_warn_line(path.as_str(), error.as_deref())
}

/// The 0.1.0 config diagnostic, restored: `[moredragoneggs] config <file> (spawn_head=<v>)`
/// (the host adds the `[moredragoneggs] ` prefix, so the line starts at `config`; `<file>` is
/// the registered name the SDK reports, where 0.1.0 printed the config dir's full path).
pub fn config_log_line(file: &str, config: &runtime::Config) -> String {
    format!("config {file} (spawn_head={})", config.spawn_head)
}

/// The 0.1.0 world diagnostic, restored in shape: `[moredragoneggs] world opened (state:
/// <stored>)`, where `<stored>` is the counter's `Debug` — `None` on a fresh save, `Some(n)`
/// after kills. 0.1.0 printed the world path after `world`; the SDK's `server_started` names
/// no path, so the line starts `world opened` (the moment it marks).
pub fn world_log_line(stored: Option<u32>) -> String {
    format!("world opened (state: {stored:?})")
}

/// The 0.1.0 kill diagnostic, restored and extended to every kill: the counter after this
/// kill (`kills=<n>`), the egg cell when an egg is placed, the head cell/facing when one is.
/// 0.1.0 logged only the egg line (`dragon kill <n>: egg at <pos>`) and a separate head line,
/// and nothing on a first kill with `spawn_head=false`; every kill now counts in the line, so
/// the first kill reads `dragon kill kills=1`.
pub fn kill_log_line(
    count: u32,
    egg: Option<[i32; 3]>,
    head: Option<([i32; 3], &'static str)>,
) -> String {
    let mut line = format!("dragon kill kills={count}");
    match (egg, head) {
        (Some(egg), Some((pos, facing))) => {
            line.push_str(&format!(
                ": egg at {egg:?}, dragon head at {pos:?} facing {facing}"
            ));
        }
        (Some(egg), None) => line.push_str(&format!(": egg at {egg:?}")),
        (None, Some((pos, facing))) => {
            line.push_str(&format!(": dragon head at {pos:?} facing {facing}"));
        }
        (None, None) => {}
    }
    line
}

/// The 0.1.0 placement warn, restored: `[moredragoneggs] could not place <name> at <pos>`
/// (the host adds the prefix), for a placement that did not land. A landed one is `None`.
pub fn place_warn_line(name: &str, pos: [i32; 3], placed: bool) -> Option<String> {
    (!placed).then(|| format!("could not place {name} at {pos:?}"))
}

/// The 0.1.0 counter-write warn, restored as `could not write <path>: <error>`: 0.1.0 logged
/// `write <path>: <error>` for `state.tsv` and `could not write <path>` for the config; the
/// SDK reports the checked relative path (`state.tsv`), not a full filesystem path. A clean
/// write (`error` is `None`) emits no line.
pub fn write_warn_line(path: &str, error: Option<&str>) -> Option<String> {
    error.map(|error| format!("could not write {path}: {error}"))
}

/// The 0.1.0 podium warn, restored verbatim: `[moredragoneggs] no podium floor at 0,0`
/// (the host adds the prefix), for a kill whose `MOTION_BLOCKING` height at the origin
/// could not be read. A resolved podium top is `None`.
pub fn podium_warn_line(top: Option<[i32; 3]>) -> Option<String> {
    top.is_none().then(|| "no podium floor at 0,0".to_string())
}

/// The 0.1.0 head warn, restored verbatim: `[moredragoneggs] no air cell for the dragon
/// head around <base>` (the host adds the prefix), for a four-try head search that found
/// no air cell beside the podium's bedrock `base`. A found cell is `None`.
pub fn head_air_warn_line(
    base: [i32; 3],
    spot: Option<([i32; 3], &'static str)>,
) -> Option<String> {
    spot.is_none()
        .then(|| format!("no air cell for the dragon head around {base:?}"))
}

impl Core {
    /// Diagnostic lines queued outside the World phase (the config read), drained by the
    /// next World-phase hook, which is where `console_log` may run.
    pub fn take_pending(&mut self) -> Vec<String> {
        std::mem::take(&mut self.pending)
    }

    /// Failed-write warn lines queued by the last pass, drained like [`Self::take_pending`].
    pub fn take_pending_warns(&mut self) -> Vec<String> {
        std::mem::take(&mut self.pending_warns)
    }
}

#[cfg(test)]
mod tests {
    use super::super::runtime;
    use super::{
        Core, Edge, Fight, config_log_line, head_air_warn_line, kill_log_line, place_warn_line,
        podium_warn_line, world_log_line, write_warn_line,
    };

    #[test]
    fn the_first_sight_seeds_the_counter() {
        let mut fight = Fight::default();
        assert_eq!(
            fight.observe(true, Some(false)),
            Edge::Seed {
                previously_killed: false
            }
        );
    }

    #[test]
    fn a_world_whose_first_kill_predates_the_port_seeds_one() {
        let mut fight = Fight::default();
        assert_eq!(
            fight.observe(true, Some(true)),
            Edge::Seed {
                previously_killed: true
            }
        );
    }

    #[test]
    fn a_fight_that_cannot_answer_still_counts_as_presence() {
        let mut fight = Fight::default();
        assert_eq!(
            fight.observe(true, None),
            Edge::Seed {
                previously_killed: false
            }
        );
        assert_eq!(fight.observe(true, None), Edge::Nothing);
        // Presence alone never counts a kill: only a fight win does (below).
        assert_eq!(fight.observe(false, None), Edge::Nothing);
    }

    #[test]
    fn a_dragon_that_stays_is_not_a_kill() {
        let mut fight = Fight::default();
        let _ = fight.observe(true, Some(false));
        for _ in 0..200 {
            assert_eq!(fight.observe(true, Some(false)), Edge::Nothing);
        }
    }

    #[test]
    fn a_dragon_that_leaves_is_not_a_kill_by_itself() {
        // The old observation counted this edge; a summoned dragon's removal (or a
        // level closing) has the same shape, so disappearance proves nothing. The
        // fight win is the only kill signal (0.2.5).
        let mut fight = Fight::default();
        let _ = fight.observe(true, Some(false));
        assert_eq!(fight.observe(false, None), Edge::Nothing);
        assert_eq!(fight.observe(false, None), Edge::Nothing);
    }

    #[test]
    fn a_respawned_dragon_does_not_rearm_anything() {
        let mut fight = Fight::default();
        let _ = fight.observe(true, Some(false));
        assert_eq!(fight.observe(false, None), Edge::Nothing);
        // The respawn: a dragon again, and the counter is seeded already.
        assert_eq!(fight.observe(true, Some(true)), Edge::Nothing);
        assert_eq!(fight.observe(false, None), Edge::Nothing);
    }

    #[test]
    fn a_fight_win_queues_exactly_one_kill() {
        let mut core = Core::default();
        assert!(!core.take_fight_won());
        core.note_fight_won();
        assert!(core.take_fight_won());
        // Drained: the same win is never counted twice.
        assert!(!core.take_fight_won());
    }

    #[test]
    fn the_config_line_names_the_resolved_value() {
        assert_eq!(
            config_log_line("moredragoneggs.conf", &runtime::Config::default()),
            "config moredragoneggs.conf (spawn_head=false)"
        );
        assert_eq!(
            config_log_line("moredragoneggs.conf", &runtime::Config { spawn_head: true }),
            "config moredragoneggs.conf (spawn_head=true)"
        );
    }

    #[test]
    fn the_world_line_names_the_stored_state() {
        assert_eq!(world_log_line(None), "world opened (state: None)");
        assert_eq!(world_log_line(Some(2)), "world opened (state: Some(2))");
    }

    #[test]
    fn the_kill_line_counts_every_kill_and_names_its_outcome() {
        // First kill: counted, no egg (vanilla's egg is vanilla's), no head configured.
        assert_eq!(kill_log_line(1, None, None), "dragon kill kills=1");
        // Second kill: the port's egg at the heightmap cell.
        assert_eq!(
            kill_log_line(2, Some([0, 67, 0]), None),
            "dragon kill kills=2: egg at [0, 67, 0]"
        );
        // Head mode, first kill: no egg, but the head is placed.
        assert_eq!(
            kill_log_line(1, None, Some(([0, 65, 1], "south"))),
            "dragon kill kills=1: dragon head at [0, 65, 1] facing south"
        );
        // Head mode, later kill: both, in the 0.1.0 shapes.
        assert_eq!(
            kill_log_line(2, Some([0, 66, 0]), Some(([0, 65, 1], "south"))),
            "dragon kill kills=2: egg at [0, 66, 0], dragon head at [0, 65, 1] facing south"
        );
    }

    #[test]
    fn a_no_kill_pass_queues_no_kill_line() {
        // Nothing pending by default, and another mod's config queues nothing either.
        let mut core = Core::default();
        assert!(core.take_pending().is_empty());
        core.config_seen("someothermod", "other.conf", "spawn_head = true\n");
        assert!(core.take_pending().is_empty());
        assert!(!core.config.spawn_head);
    }

    #[test]
    fn a_refused_placement_warns_with_the_block_and_its_cell() {
        // 0.1.0's shape: `could not place {name} at {pos:?}` for the egg and the wall head.
        assert_eq!(
            place_warn_line(runtime::DRAGON_EGG, [0, 67, 0], false).as_deref(),
            Some("could not place minecraft:dragon_egg at [0, 67, 0]")
        );
        assert_eq!(
            place_warn_line(runtime::DRAGON_WALL_HEAD, [0, 65, 1], false).as_deref(),
            Some("could not place minecraft:dragon_wall_head at [0, 65, 1]")
        );
        // A landed placement emits no warn line.
        assert_eq!(place_warn_line(runtime::DRAGON_EGG, [0, 67, 0], true), None);
    }

    #[test]
    fn a_failed_state_write_warns_with_the_file_and_the_error() {
        // The 0.1.0 `write {path}: {error}` shape, read as `could not write …`.
        assert_eq!(
            write_warn_line(runtime::STORE_FILE, Some("Permission denied (os error 13)"))
                .as_deref(),
            Some("could not write state.tsv: Permission denied (os error 13)")
        );
        // A clean write emits no warn line.
        assert_eq!(write_warn_line(runtime::STORE_FILE, None), None);
    }

    #[test]
    fn a_missing_podium_floor_warns_at_the_origin() {
        // 0.1.0's shape: `no podium floor at 0,0` when the heightmap cannot answer.
        assert_eq!(
            podium_warn_line(None).as_deref(),
            Some("no podium floor at 0,0")
        );
        // A resolved podium top emits no warn line.
        assert_eq!(podium_warn_line(Some([0, 66, 0])), None);
    }

    #[test]
    fn a_head_with_no_air_cell_warns_around_the_podium_base() {
        // 0.1.0's shape: `no air cell for the dragon head around {base:?}`.
        assert_eq!(
            head_air_warn_line([0, 65, 0], None).as_deref(),
            Some("no air cell for the dragon head around [0, 65, 0]")
        );
        // A found air cell (the head will be placed there) emits no warn line.
        assert_eq!(
            head_air_warn_line([0, 65, 0], Some(([0, 65, 1], "south"))),
            None
        );
    }

    #[test]
    fn our_config_read_queues_one_line_once() {
        let mut core = Core::default();
        core.config_seen(
            "moredragoneggs",
            "moredragoneggs.conf",
            "spawnHead = true\n",
        );
        assert_eq!(
            core.take_pending(),
            ["config moredragoneggs.conf (spawn_head=true)"]
        );
        // Drained: a second drain (the next World-phase hook) emits nothing again.
        assert!(core.take_pending().is_empty());
    }
}
