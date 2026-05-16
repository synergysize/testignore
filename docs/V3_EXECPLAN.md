# Finalize DAEMONS V3-Only Contracts Repo

This ExecPlan is a living document. The sections `Progress`, `Surprises & Discoveries`, `Decision Log`, and `Outcomes & Retrospective` must be kept up to date as work proceeds.

This plan follows `~/.codex/PLANS.md`.

## Purpose / Big Picture

The goal is to make the public `aklo360/daemons` GitHub repository present only the DAEMONS V3 smart-contract system. After this change, a reader cloning the repo should see V3 contracts, V3 tests, V3 documentation, and pinned dependencies only. Historical deployments, local art batches, old baseline contracts, website code, and agent context must not be part of the tracked public repo.

## Progress

- [x] 2026-05-15 17:00Z: Hardened the V3 candidate after HALO-style launch-hook review: removed `DaemonItemEscrow`, removed request/finalize/cancel wrapping, made wrapping atomic, removed wrapper enable/pause state, constructor-bound the hook token and fee recipient, removed hook owner/admin setters, fixed launch tax constants in bytecode, and updated the website wrapper call path.
- [x] 2026-05-15 19:00Z: Closed the follow-up seven-item audit list: canonical DAEMON/ETH pool lock, non-ETH pool rejection, no price-limited partial-fill taxed swaps, hookData recipient parsing, pull-based fee accrual, cumulative same-block mint contexts, PoolManager native-object transfer rejection, and launch-sealed trait entropy. The current implementation now uses strict recipient hookData.
- [x] 2026-05-15 22:00Z: Closed the second-pass launch-safety audit items that preserve bundle simplicity: bootstrap-only PoolManager returns, post-launch DAEMON liquidity-add rejection, objectless initial-owner distribution rejection coverage, protected wrapper/hook/renderer receiver policy, owner-only redeem, context-local mint seeds, Permit2 opt-out, metadata typo fixes, default `ffi = false`, and an auditable deployment checklist. Verification now passes `42/42`.
- [x] 2026-05-16 00:00Z: Reverted the unsafe wrong-thread hardening commits, reapplied only durable lifecycle fixes, fixed the tracked Sepolia deploy script hook permission mask through `DaemonHookPermissions`, cleaned up stale public docs/smoke-script drift, and pushed the verified V3 head to `aklo360-origin/main`.
- [x] 2026-05-13 00:00Z: Identified tracked legacy contract directories, old baseline tests, and non-V3 docs.
- [x] 2026-05-13 00:00Z: Removed tracked legacy marketplace, wrapper, SVG, hook, token, and native-object baseline contracts from the repo.
- [x] 2026-05-13 00:00Z: Removed old baseline tests and renamed the active suite to `test/DaemonV3.t.sol`.
- [x] 2026-05-13 00:00Z: Replaced public docs with V3-only README, architecture, spec, and this V3 repo-finalization plan.
- [x] 2026-05-13 00:00Z: Ran `forge build`, `forge test -vv`, and `forge build --sizes --skip script` on the cleaned tree; all passed.
- [x] 2026-05-13 00:00Z: Ran the stale-name scan over V3 public surfaces; no older product-surface hits remained.
- [x] Commit and push the V3-only repo state.

## Surprises & Discoveries

- The V3 product code still legitimately needs a few generic helper files under `src/project/contracts/library/` and `src/project/contracts/token/`. These are not old product surfaces; they are active dependencies for `DaemonHook`, `DaemonToken`, and `DaemonItemNFT`.

## Decision Log

- Decision: Keep the DAEMONS launch hook deliberately simpler than HALO-style phase/refund hooks.
  Rationale: Public HALO chatter did not yield a confirmed exploit writeup, but verified source shows a much larger risk surface: refund reservoir, inscribed-wallet bypass, sentinel toggle, admin sweep, hookData refund recipient decoding, and negative effective buy-tax phases. DAEMONS should keep fixed ETH-side tax deltas, no whitelist, no refunds, no sweep, and no mutable hook admin.
  Date/Author: 2026-05-15 / AKLO + Codex

- Decision: Remove the wrapper escrow/request fallback before mainnet.
  Rationale: Atomic `wrap(objectId)` is simpler, gives fewer state transitions to exploit, and still preserves the UPEG-style ERC20-native object to ERC721 wrapper invariant.
  Date/Author: 2026-05-15 / AKLO + Codex

- Decision: Seal trait scheduling with launch/pool entropy instead of raw public object-ID slots.
  Rationale: Object-ID deterministic scheduling is useful for no-duplicate distribution, but raw public rare slots are targetable before launch. V3 now uses a launch-sealed affine permutation over the same deterministic schedule so the collection keeps no-duplicate coverage without exposing bare rare positions.
  Date/Author: 2026-05-15 / AKLO + Codex

- Decision: Remove old public deployment reports and earlier-version spec notes from tracked docs.
  Rationale: The user asked for GitHub docs to contain only V3. Historical tx information can remain in local ignored context or Git history, but it should not be part of the current public docs.
  Date/Author: 2026-05-13 / Codex

- Decision: Keep required generic helper contracts instead of moving them during this cleanup.
  Rationale: They are active V3 dependencies and moving them would create unnecessary import churn immediately before deployment readiness checks.
  Date/Author: 2026-05-13 / Codex

## Outcomes & Retrospective

The cleaned tree builds and tests as the V3-only candidate. After the follow-up hardening passes, `forge test -vv` passes `52/52`; `forge build --sizes --skip script` reports every product contract below EIP-170. The public docs no longer carry old spec correction ledgers; the previous Sepolia deployment evidence is preserved only as a historical V2 on-chain reference.

## Context and Orientation

The V3 product contracts live under `src/project/contracts/daemons/`. `DaemonToken` is the ERC20 plus native object adapter. `Dmn` is the native object registry under `src/project/contracts/dmn/`. `DaemonHook` is the Uniswap v4 hook. `DaemonRenderer`, `DaemonArtData`, and `DaemonCorruption` produce on-chain SVG and metadata. `DaemonItemNFT` is the ERC721 wrapper.

The active test suite is `test/DaemonV3.t.sol`.

## Plan of Work

Keep only active V3 contract dependencies, V3 tests, and V3 docs in the tracked repo. Remove stale tracked files. Update names, comments, and deterministic salt labels that still refer to earlier product generations. Then rerun all verification commands and push.

## Concrete Steps

Run from `/Users/aklo/projects/daemons`:

    forge build
    forge test -vv
    forge build --sizes --skip script

Before committing, inspect:

    git status --short
    git diff --cached --name-only

The staged file list should not contain `.codex`, `.claude`, generated media, old baseline contract directories, website files, broadcast logs, or secrets.

## Validation and Acceptance

Acceptance requires:

- all Foundry tests pass;
- product sizes remain below EIP-170;
- a stale-name scan over `src/project/contracts`, `test`, `README.md`, and `docs` has no older product-surface hits;
- GitHub push succeeds to the intended public remote, currently `aklo360-origin/main`.

## Idempotence and Recovery

All removals are ordinary Git-tracked changes and can be inspected before commit with `git diff --cached`. If a required helper was removed accidentally, restore only that helper from the previous commit and rerun tests.

## Interfaces and Dependencies

Keep existing pinned Solidity dependencies in `src/npm/`: Solady, OpenZeppelin contracts, OpenZeppelin Uniswap hooks, and Uniswap v4 core. Do not add new dependencies for this cleanup.
