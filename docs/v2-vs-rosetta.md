# v2 (this repo) vs Rosetta — architectural comparison

> Supersedes [`auto-rebalancer-safe-modules-vs-rosetta.md`](auto-rebalancer-safe-modules-vs-rosetta.md)
> for the v2 (3-tier proxy) architecture. The v1 comparison is preserved
> for historical context.

---

## TL;DR

| | **This repo (v2)** | **Rosetta** |
|---|---|---|
| Per-user account | **Gnosis Safe v1.5** + thin per-protocol-direction modules | **ERC-4337/ERC-7579 smart account** + Smart Sessions validator |
| Singleton execution layer | **Per-protocol proxies** (`AaveV3Proxy`, `CompoundV3Proxy`, `Erc4626Proxy`, `MapleRedemptionProxy`, `LidoStEthWithdrawalProxy`) | **Per-protocol proxies** (`MorphoProxy` — recovered; `AaveProxy` — inferred) |
| Authentication of the bot | Per-module immutable `rebalancerBot` + live `isOwner(safe, msg.sender)` fallback | Smart Sessions validator on the smart account checks signature + walks action-policy tree |
| Whitelist | On the Proxy, curated by `WHITELISTER_ROLE` (same mechanism as Rosetta) | On the proxy, curated by Rosetta's `WHITELISTER_ROLE` |
| Routing fee | `0.0001 %` on `Erc4626Proxy.reallocate` (same fee, same operation, capped at `MAX_FEE = 0.1 %`) | `0.0001 %` on `MorphoProxy.reallocate`, capped at `MAX_FEE = 0.1 %` |
| Pause + reentrancy + same-block guards | All three, on every proxy | All three, on MorphoProxy |
| Asset/target binding sanity at whitelist time | `_verifyAssetTargetBinding` per protocol family | `IERC4626(vault).asset() == asset` |
| Allowance revocation on `removeTarget` | Yes — `IERC20.forceApprove(target, 0)` | Yes — `IERC20(asset).approve(vault, 0)` |
| Protocol surface | Aave V3, Sparklend, Compound V3, Sky, Spark, Fluid, Morpho, Maple, Lido, Ethena | Morpho + Aave |
| Multi-phase protocols | First-class: Maple queue (request/process/redeem), Ethena cooldown/unstake, Lido withdrawal request | None |
| Gas | User-paid (Safe tx) | Paymaster-sponsored |
| Withdrawal-destination lock | Solidity-pinned recipient in proxy (`msg.sender = Safe`) | Smart Sessions `ParamCondition` on `receiver` |
| Chains | Ethereum mainnet (one configured) | HyperEVM + Base |

The execution layer is now **structurally identical to Rosetta's
MorphoProxy pattern**: singleton per-protocol proxies, whitelist curated
by an admin role, the same set of safety modifiers (`whenNotPaused`,
`nonReentrant`), the same same-block guard, the same `0.0001 %` routing
fee on `reallocate` only, the same admin role separation
(`DEFAULT_ADMIN_ROLE`, `WHITELISTER_ROLE`, `FEE_MANAGER_ROLE`,
`PAUSER_ROLE`).

What still differs is the **per-user account substrate** (Safe + Zodiac
modules vs ERC-7579 + Smart Sessions) and the **protocol catalog**
(broader here, plus three multi-phase verticals that have no Rosetta
analog).

---

## On-chain constraint parity check

Going through the 26 constraints catalogued in
[`Rosetta-MorphoProxy-On-chain-constraints.md`](Rosetta-MorphoProxy-On-chain-constraints.md):

| # | Constraint | v1 status | **v2 status** |
|---|---|---|---|
| 1 | `assetTargetWhitelist` admin mapping | Equivalent via per-module deploy | **Identical** — `BaseProxy.assetTargetWhitelist` |
| 2 | Asset/target binding sanity at whitelist | Missing (Gap C) | **Added** — `_verifyAssetTargetBinding` per proxy |
| 3 | Same-block reallocation guard | Missing (Gap B) | **Added** — `BaseProxy.lastActionTimestamp` |
| 4 | `validateData` sorted-list proof | N/A | N/A (per-module deploy makes this redundant) |
| 5–8 / 21 | Routing fee + cap + admin ops | None | **Added** — `Erc4626Proxy.reallocate` charges `0.0001 %`, capped at `MAX_FEE = 0.1 %` |
| 9 / 10 | Global pause | Per-Safe `disableModule` only | **Added** — `Pausable` on every Proxy with `PAUSER_ROLE` |
| 11 | `nonReentrant` | Missing (Gap A) | **Added** — OZ `ReentrancyGuard` on Proxy + private guard on Module |
| 12 | `safeTransferFrom` (USDT-safe) | Equivalent | **Identical** — `BaseProxy` uses `SafeERC20` |
| 13 | `safeIncreaseAllowance` | Equivalent | **Identical** — `BaseProxy` |
| 14 | Allowance revocation on delisting | Partial (only on deposit re-zero) | **Added** — `BaseProxy._removeTarget` calls `forceApprove(target, 0)` |
| 15 | `TargetAlreadyWhitelisted` revert | Equivalent | **Identical** |
| 16 | `TargetNotWhitelisted` revert | Equivalent | **Identical** |
| 17 | `AssetMismatch` revert | Weaker (deploy-time only) | **Added** — Proxy-side check at `whitelistTarget` time |
| 18 | Batch whitelist ops | None | **Added** — `batchWhitelistTargets`, `batchRemoveTargets` |
| 19 | `SameTargetReallocation` revert | N/A | **Added** for Erc4626 reallocate |
| 20 | Zero-arg checks | Present | **Present** — `BaseProxy` + module |
| 22 | `AddressNotFound` (sorted-list proof) | N/A | N/A |
| 23 | AccessControl with 4 roles | Single owner | **Added** — `DEFAULT_ADMIN_ROLE`, `WHITELISTER_ROLE`, `FEE_MANAGER_ROLE`, `PAUSER_ROLE` |
| 24 | Structured events | Module-level only | **Both** — `BaseProxyEvents` + per-module events |
| 25 | Ground-truth `balanceOf` delta measurement | Yes | **Yes** — proxy + module |
| 26 | Recipient pinning in calldata | Module-level (Solidity literal) | **Both layers** — module passes Safe to proxy; proxy uses `msg.sender` |

**Score**: 26/26 of Rosetta's MorphoProxy invariants are now expressed
somewhere in v2 (proxy, module, or both). The three gaps identified for
v1 are all closed.

---

## Can we use Rosetta's *actual deployed* MorphoProxy with Safe + custom modules?

This is the most interesting architectural question raised during the v2
review.

### The short answer

**Yes — provided the MorphoProxy is deployed on the chain you operate
on.** Rosetta's MorphoProxy is permissionless: any `msg.sender` may call
`deposit`/`redeem`/`reallocate` as long as the `(asset, vault)` pair is
admin-whitelisted. A Safe driving a thin module that forwards to
MorphoProxy would behave identically to a Rosetta smart account doing
the same.

### The longer answer

**1. MorphoProxy.deposit doesn't care who the caller is.** Reading the
recovered source at
[`../../rosetta/onchain-source/00_unknown_0.sol`](../../rosetta/onchain-source/00_unknown_0.sol):

```solidity
function deposit(address vaultAddress, address assetAddress, uint256 assets, bytes calldata data)
    external whenNotPaused nonReentrant
    returns (uint256 shares)
{
    if (assetAddress == address(0)) revert MorphoProxy_ZeroAddress();
    if (assets == 0) revert MorphoProxy_ZeroAmount();
    if (lastDepositTimestamp[assetAddress][msg.sender] == block.timestamp) {
        revert MorphoProxy_SameBlockReallocation();
    }
    if (data.length > 0) validateData(data, vaultAddress);
    if (!assetVaultWhitelist[assetAddress][vaultAddress]) {
        revert MorphoProxy_VaultNotWhitelisted(assetAddress, vaultAddress);
    }
    lastDepositTimestamp[assetAddress][msg.sender] = block.timestamp;
    IERC4626 metaMorphoVault = IERC4626(vaultAddress);
    IERC20 assetToken = IERC20(assetAddress);
    assetToken.safeTransferFrom(msg.sender, address(this), assets);
    assetToken.safeIncreaseAllowance(vaultAddress, assets);
    shares = metaMorphoVault.deposit(assets, msg.sender);   // shares mint to msg.sender
    emit MorphoProxyEvents.Deposit(msg.sender, vaultAddress, assets, shares);
}
```

`msg.sender` can be anything — a Rosetta smart account, a multisig
wallet, a Safe, or a personal EOA. The proxy:

- pulls `assets` from `msg.sender` (requires prior approval),
- deposits and mints shares to `msg.sender`,
- writes the same-block guard against `msg.sender`,
- emits an event indexed by `msg.sender`.

Substitute `msg.sender = the user's Safe` and everything still works.
Shares mint to the Safe. Same-block guard tracks the Safe. Events show
the Safe.

The same property holds for `redeem` (msg.sender owns the vault shares,
sends to `receiver`) and `reallocate` (msg.sender pays the fee, the new
shares mint to msg.sender).

### 2. What a "Use-Rosetta-MorphoProxy" Safe module would look like

The minimal Safe-side stack to call Rosetta's MorphoProxy directly:

```solidity
// One thin module per (Safe, asset, MetaMorpho vault).
contract RosettaMorphoDepositModule is BaseRebalancerModule {
    constructor(address safe_, address rosettaMorphoProxy_, address vault_, address asset_, address rebalancerBot_)
        BaseRebalancerModule(safe_, rosettaMorphoProxy_, vault_, asset_, rebalancerBot_)
    {}

    function deposit(uint256 amount) external nonReentrant {
        _checkAuthorized();
        _drive(asset, abi.encodeCall(IERC20.approve, (proxy, 0)));
        _drive(asset, abi.encodeCall(IERC20.approve, (proxy, amount)));
        _drive(proxy, abi.encodeCall(IRosettaMorphoProxy.deposit, (target, asset, amount, "")));
        _drive(asset, abi.encodeCall(IERC20.approve, (proxy, 0)));
    }
}
```

Identical shape to `MorphoVaultDepositModule` in this repo, just pointed
at Rosetta's MorphoProxy address instead of our own `Erc4626Proxy`.

### 3. What it would COST us to do that

Pros:
- Zero new proxy code to audit.
- Inherit Rosetta's whitelist curation — they decide which MetaMorpho
  vaults are blessed. If you trust their curation more than your own
  admin's, this is a feature.
- Rosetta's same-block guard, pause, and fee mechanism all apply
  automatically.

Cons:
- **Chain limitation**: Rosetta's MorphoProxy
  (`0xAf49B5164832Dfd3501fB8B56c9EcD1e548D730E`) is deployed on
  **HyperEVM, not Ethereum mainnet**. If your users are on mainnet,
  there is no Rosetta proxy to call. (The Rosetta team likely has a
  similarly-shaped contract on Base, but again — not mainnet.)
- **Curation dependency**: Rosetta chooses which vaults are whitelisted.
  If they delist a vault you wanted, your users' deposits to it stop
  working. If they pause MorphoProxy in an incident, every user is
  blocked. You don't control this.
- **Fee leak**: every `reallocate` you trigger pays `0.0001 %` to
  Rosetta's `feeRecipient` (whatever they set it to). You earn no
  routing fee for your own operational work.
- **Off-chain coupling**: Rosetta's MorphoProxy is the on-chain anchor
  of a larger off-chain product (Indexer, Circular, paymaster, Smart
  Sessions tooling). Building on top of a contract maintained for a
  different product's roadmap is fragile — they can change `MAX_FEE`,
  rotate fee recipient, add or remove whitelisted vaults, or pause
  unilaterally.
- **Scope**: covers Morpho only. You'd still need your own proxies for
  Aave, Compound, Sparklend, Sky, Spark, Fluid, Maple, Lido, Ethena.

### 4. The verdict

**Architecturally yes, operationally no.** It's a clean educational
exercise demonstrating that the Safe + custom-module pattern is
ABI-compatible with Rosetta's smart-account-driven pattern; both reduce
to "an EOA-or-contract calls MorphoProxy with allowance set." But for a
production product you don't want your business logic dependent on
another company's contract — you want your own proxy on your own admin
keys.

The v2 design in this repo deliberately implements **the same pattern,
not the same contract**: same invariants, same role separation, same
fee mechanism, same default fee value (`0.0001 %`), same `MAX_FEE`
(`0.1 %`), same event schema shapes. You can think of v2's `Erc4626Proxy`
as "MorphoProxy reimplemented as a Solidity sibling, deployed on
Ethereum mainnet under our admin keys, covering not just MetaMorpho but
every ERC-4626 vault including Sky / Spark / Fluid / Maple-deposit /
Ethena-deposit."

If Rosetta later deploys a mainnet MorphoProxy and we wanted to migrate
some users to use theirs, the migration is a one-time per-Safe
operation: `disableModule(ourMorphoModule)` + `enableModule(rosettaMorphoModule)`,
new module pointing at Rosetta's address. Modules are
revocable-and-replaceable by design.

---

## Where v2 still differs from Rosetta (and why)

These remain genuine architectural differences after v2:

| Property | v2 (this repo) | Rosetta |
|---|---|---|
| Per-user account | Safe v1.5 | ERC-7579 modular account (Biconomy Nexus / Kernel / Safe7579) |
| Authentication of the bot | Safe module's `rebalancerBot` immutable + Safe `isOwner` fallback | Smart Sessions validator: ECDSA sig + permission-tree walk |
| Onboarding gas | User-paid Safe tx | Paymaster-sponsored |
| Multi-chain by default | No (one chain configured) | Yes (counterfactual smart account address across chains) |
| Risk intelligence product | None | Circular (39 analytical tools) |
| Block-level Indexer | None | First-class |
| Withdrawal destination lock | Safe module pins `receiver = Safe` in calldata + Proxy uses `msg.sender` (= Safe) as the recipient inside the protocol call | Smart Sessions `ParamCondition` on `receiver` param + MorphoProxy `msg.sender` (= smart account) |
| One-step exit to EOA | No — withdrawals land in Safe; owner signs a Safe tx to move out | Yes — redeem can send straight to owner EOA |
| Multi-phase protocols (Maple queue, Lido queue, Ethena cooldown) | First-class — separate modules per phase | None |

These are deliberate trade-offs:

- **Safe substrate** has billions in production AUM, mature multisig
  ergonomics, native hardware-wallet support, and is the natural choice
  for institutional users. ERC-7579 is newer and shines for retail-UX
  scenarios.
- **No paymaster** keeps things simple and removes a sponsorship
  dependency. If we want gas sponsorship later, the proxies are
  compatible with any Safe-side relayer pattern.
- **Two-step exit** (vault → Safe → owner) is safer-by-default for
  institutional flows but adds a UX step for retail. The choice
  reflects target user.
- **Multi-phase protocol support** is an explicit product requirement
  here and absent in Rosetta's current catalog. Adding Maple / Lido /
  Ethena to Rosetta would require expanding the smart-account session
  policy schema and likely deploying additional proxies (MapleProxy,
  LidoProxy, EthenaProxy) of the same shape we already ship.

---

## Conceptual final picture

```
┌─────────────────────────────────────────────────────────────────┐
│  Both products = (per-user account) × (singleton per-protocol  │
│                   proxy with admin-curated whitelist)           │
│                                                                 │
│  Rosetta picks: ERC-7579 + Smart Sessions on the user side     │
│  This repo:     Safe v1.5 + per-protocol thin modules           │
│                                                                 │
│  Both:          identical proxy-tier semantics                  │
│                 (whitelist + pause + reentrancy + same-block    │
│                  + fee on reallocate + role separation)         │
└─────────────────────────────────────────────────────────────────┘
```

After v2, this repo IS the Safe-substrate version of Rosetta. Same
defensive structure, deeper protocol coverage, native multi-phase
support. The only real choice left is which user-side substrate fits
your users.
