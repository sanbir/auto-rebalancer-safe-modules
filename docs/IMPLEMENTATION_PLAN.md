# Implementation Plan — Auto-Rebalancer Safe Modules

> Working document. Update as work progresses.

## Goal

Mirror the `defi-withdrawal-safe-modules` repo's tech and structure, but
provide a **deposit + withdrawal** Safe-module pair for each of the
P2P Auto-Rebalancer's supported yield venues. The Safe holds funds
directly (no Mellow Subvault), and a `rebalancerBot` immutable per module
is the off-chain executor.

## Constraints

- **No mocks anywhere.** Tests fork mainnet at a fixed block (`FORK_BLOCK = 25025000`).
- **`MAINNET_RPC_URL`** read from env at test time. Never committed.
- **`ETHERSCAN_API_KEY`** read from env when fetching contract metadata. Never committed.
- Protocol calldata verified against either:
  - In-tree source under `/Users/alex/RustroverProjects/mellow/{aave,compound,sparklend,spark,fluid,morpho,sky,maple,lido,ethena}`, OR
  - The sister repo's already-verified interfaces (`defi-withdrawal-safe-modules/src/interfaces`), OR
  - Mainnet Etherscan verified-source pages.
- Per-test scenario: deploy Safe → enable module(s) → seed Safe with asset → execute module-driven deposit → assert on real protocol-side balance → module-driven withdrawal → assert recovery.
- No `vm.mockCall`, ever. Live mainnet contracts only.

## Routes table (verified mainnet addresses)

| # | Route | Protocol contract | Asset | Module pair |
|---|---|---|---|---|
| 1 | aave-v3:USDC | Pool `0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2` | USDC | `AaveV3{Deposit,Withdrawal}Module` |
| 2 | aave-v3:USDT | Pool `0x87870Bca…` | USDT | `AaveV3{Deposit,Withdrawal}Module` |
| 3 | sparklend:USDS | Pool `0xC13e21B648A5Ee794902342038FF3aDAB66BE987` | USDS | `Sparklend{Deposit,Withdrawal}Module` |
| 4 | sparklend:USDT | Pool `0xC13e21B6…` | USDT | `Sparklend{Deposit,Withdrawal}Module` |
| 5 | compound-v3:USDC | cUSDCv3 `0xc3d688B66703497DAA19211EEdff47f25384cdc3` | USDC | `CompoundV3{Deposit,Withdrawal}Module` |
| 6 | compound-v3:USDT | cUSDTv3 `0x3Afdc9BCA9213A35503b077a6072F3D0d5AB0840` | USDT | `CompoundV3{Deposit,Withdrawal}Module` |
| 7 | sky-savings:USDS | sUSDS `0xa3931d71877C0E7a3148CB7Eb4463524FEc27fbD` | USDS | `SkySavingsUsds{Deposit,Withdrawal}Module` |
| 8 | sky-dsr:DAI | sDAI `0x83F20F44975D03b1b09e64809B757c47f942BEeA` | DAI | `SkyDsr{Deposit,Withdrawal}Module` |
| 9 | spark-savings:USDC | sUSDC `0xBc65ad17c5C0a2A4D159fa5a503f4992c7B545FE` | USDC | `SparkSavings{Deposit,Withdrawal}Module` |
| 10 | fluid-lend:USDC | fUSDC `0x9Fb7b4477576Fe5B32be4C1843aFB1e55F251B33` | USDC | `FluidLend{Deposit,Withdrawal}Module` |
| 11 | fluid-lend:USDT | fUSDT `0x5C20B550819128074FD538Edf79791733ccEdd18` | USDT | `FluidLend{Deposit,Withdrawal}Module` |
| 12 | morpho-steakhouse:USDC | steakUSDC `0xBEEF01735c132Ada46AA9aA4c54623cAA92A64CB` | USDC | `MorphoVault{Deposit,Withdrawal}Module` |
| 13 | morpho-steakhouse:USDT | steakUSDT `0xbEef047a543E45807105E51A8BBEFCc5950fcfBa` | USDT | `MorphoVault{Deposit,Withdrawal}Module` |
| 14 | morpho-gauntlet:USDC | gtUSDC `0xdd0F28e19C1780eB6396170735D45153D261490d` | USDC | `MorphoVault{Deposit,Withdrawal}Module` |
| 15 | morpho-gauntlet-core | gtUSDCcore `0x8eB67A509616cd6A7c1B3c8C21D48FF57df3d458` | USDC | `MorphoVault{Deposit,Withdrawal}Module` |
| 16 | maple:syrupUSDC | syrupUSDC `0x80ac24aA929eaF5013f6436cdA2a7ba190f5Cc0b` | USDC | `MapleDepositModule` + `MapleRequestRedeemModule` + `MapleRedeemModule` |
| 17 | maple:syrupUSDT | syrupUSDT `0x356B8d89c1e1239Cbbb9dE4815c39A1474d5BA7D` | USDT | same as #16 |
| 18 | lido:stETH | stETH `0xae7ab96520DE3A18E5e111B5EaAb095312D7fE84` + WithdrawalQueue `0x889edC2eDab5f40e902b864aD4d7AdE8E412F9B1` | ETH↔stETH | `LidoStEthDepositModule` + `LidoStEthWithdrawalRequestModule` |
| 19 | ethena:sUSDe | sUSDe `0x9D39A5DE30e57443BfF2A8307A4256c8797A3497` | USDe | `EthenaSUSDeDepositModule` + `EthenaSUSDeCooldownModule` + `EthenaSUSDeUnstakeModule` |

## Architecture

```
src/
├── base/
│   ├── BaseRebalancerModule.sol         (abstract — auth + execTransactionFromModule)
│   ├── BaseDepositModule.sol            (abstract — approve→supply→re-zero)
│   ├── BaseWithdrawalModule.sol         (abstract — single redeem/withdraw)
│   ├── Erc4626DepositModule.sol         (concrete — IERC4626.deposit(amount, safe))
│   └── Erc4626WithdrawalModule.sol      (concrete — IERC4626.redeem(shares, safe, safe))
├── interfaces/
│   ├── IERC20Min.sol
│   ├── IERC4626Min.sol
│   ├── IAaveV3Pool.sol
│   ├── IComet.sol
│   ├── IMaplePool.sol
│   ├── ILido.sol                        (IStETH + ILidoWithdrawalQueue)
│   └── IEthena.sol                      (IStakedUSDe + cooldown)
├── aave-v3/
│   ├── AaveV3DepositModule.sol
│   └── AaveV3WithdrawalModule.sol
├── sparklend/
│   ├── SparklendDepositModule.sol       (extends AaveV3DepositModule)
│   └── SparklendWithdrawalModule.sol    (extends AaveV3WithdrawalModule)
├── compound-v3/
│   ├── CompoundV3DepositModule.sol
│   └── CompoundV3WithdrawalModule.sol
├── sky/
│   ├── SkySavingsUsdsDepositModule.sol
│   ├── SkySavingsUsdsWithdrawalModule.sol
│   ├── SkyDsrDepositModule.sol
│   └── SkyDsrWithdrawalModule.sol
├── spark/
│   ├── SparkSavingsDepositModule.sol
│   └── SparkSavingsWithdrawalModule.sol
├── fluid/
│   ├── FluidLendDepositModule.sol
│   └── FluidLendWithdrawalModule.sol
├── morpho/
│   ├── MorphoVaultDepositModule.sol
│   └── MorphoVaultWithdrawalModule.sol
├── maple/
│   ├── MapleDepositModule.sol           (deposit is plain 4626)
│   ├── MapleRequestRedeemModule.sol     (Step 1: pool.requestRedeem)
│   └── MapleRedeemModule.sol            (Step 2: pool.redeem after queue processing)
├── lido/
│   ├── LidoStEthDepositModule.sol       (ETH → stETH.submit)
│   └── LidoStEthWithdrawalRequestModule.sol  (stETH → queue NFT)
└── ethena/
    ├── EthenaSUSDeDepositModule.sol     (USDe → sUSDe; plain 4626)
    ├── EthenaSUSDeCooldownModule.sol    (Step 1: cooldownShares)
    └── EthenaSUSDeUnstakeModule.sol     (Step 2: unstake after cooldown)

test/
├── BaseFork.t.sol                       (shared fork + 1-of-1 Safe deployment)
├── aave-v3/AaveV3.t.sol                 (USDC + USDT routes + negative tests)
├── sparklend/Sparklend.t.sol            (USDS + USDT)
├── compound-v3/CompoundV3.t.sol         (USDC + USDT)
├── sky/Sky.t.sol                        (sUSDS + sDAI)
├── spark/SparkSavings.t.sol             (sUSDC)
├── fluid/FluidLend.t.sol                (fUSDC + fUSDT)
├── morpho/MorphoVault.t.sol             (Steakhouse USDC/USDT + Gauntlet USDC Prime/Core)
├── maple/Maple.t.sol                    (syrupUSDC + syrupUSDT, full request→process→redeem)
├── lido/Lido.t.sol                      (stake + withdrawal-request)
└── ethena/Ethena.t.sol                  (deposit + cooldown + warp + unstake)
```

## Build / test loop

```bash
# Source the local .env (NOT committed)
export $(grep -v '^#' .env | xargs)

forge build
forge test                                        # full suite
forge test --mt test_FullFlow_AaveV3Usdc -vvvvv   # single route, full trace
```

## Status checklist

### Source code
- [x] `BaseRebalancerModule`, `BaseDepositModule`, `BaseWithdrawalModule`
- [x] `Erc4626DepositModule`, `Erc4626WithdrawalModule`
- [x] Aave V3 deposit + withdrawal
- [x] Sparklend (extends Aave V3)
- [x] Compound V3 deposit + withdrawal
- [x] Sky Savings USDS + Sky DSR
- [x] Spark Savings USDC
- [x] Fluid fUSDC + fUSDT
- [x] MetaMorpho (Steakhouse + Gauntlet)
- [x] Maple (deposit + request + redeem)
- [x] Lido (stake + request)
- [x] Ethena (deposit + cooldown + unstake)
- [x] Interfaces (`IERC20Min`, `IERC4626Min`, `IAaveV3Pool`, `IComet`, `IMaplePool`, `ILido`, `IEthena`)

### Tests
- [x] `BaseFork.t.sol` shared scaffolding
- [x] Aave V3 (full flow + negatives)
- [x] Sparklend (USDS + USDT)
- [x] Compound V3 (USDC + USDT)
- [x] Sky (sUSDS + sDAI)
- [x] Spark Savings (sUSDC)
- [x] Fluid (fUSDC + fUSDT)
- [x] MetaMorpho (Steakhouse + Gauntlet)
- [x] Maple (syrupUSDC + syrupUSDT with permission grant + manual mode + process + redeem)
- [x] Lido (stake + withdrawal request — claim out of scope, see ADR)
- [x] Ethena (deposit + cooldown + warp 7 days + unstake)

### Documentation
- [x] `docs/IMPLEMENTATION_PLAN.md` (this file)
- [x] `docs/ADR.md`
- [x] `README.md`

## Key design decisions

1. **End-user Safe, not a Mellow curator Safe.** Funds live directly in the
   Safe; there is no `Subvault.call` wrapping. The outer call shape becomes
   `safe.execTransactionFromModule(target | asset, value, data, Call)`.

2. **`rebalancerBot` immutable + Safe-owner fallback.** The bot is a separate
   key bound at module construction; rotation = redeploy + `disableModule`.
   Safe owners retain manual fallback authority via the same module entry
   functions (live `isOwner` lookup).

3. **Approve hygiene baked in.** Every ERC-20 deposit module does
   `approve(target, 0) → approve(target, amount) → supply → approve(target, 0)`
   to defeat both USDT's "non-zero → non-zero requires reset" requirement and
   any residual allowance attack surface after the call.

4. **Recipient pinned in calldata.** Every protocol call uses the variant
   that takes the recipient as an explicit parameter (Aave `onBehalfOf`,
   Comet `supplyTo`/`withdrawTo`, ERC-4626 `receiver`/`owner`, Maple
   `requestRedeem(shares, owner)`, Lido `requestWithdrawals(amounts, owner)`,
   Ethena `unstake(receiver)`). The recipient is set to `safe` at construction
   and embedded in calldata — not a runtime parameter.

5. **Multi-phase protocols modelled as separate modules.** Maple
   (request → process → redeem), Lido (stake / request / claim), and Ethena
   (deposit / cooldown / unstake) each ship as multiple discrete modules with
   one entry point per phase. Avoids "atomic but wrong-order" pitfalls.

6. **Balance delta = ground truth.** Even when the protocol returns a
   numeric result (Aave, ERC-4626), the module computes
   `balanceOf(asset, safe)` before and after, returns the delta, and reverts
   if the delta is wrong-signed. Catches the Comet "no return value" class
   uniformly.

7. **Tests deal assets directly to the Safe with `deal(token, safe, amount, true)`.** The
   `true` argument adjusts `totalSupply` for tokens that track it (USDT, USDC,
   USDS, DAI, USDe). For Lido we use `vm.deal` for native ETH.

8. **ONCHAIN_COMPACT verifier wrapping is absent.** Unlike the sister repo,
   there is no Mellow Verifier to preflight against. The Safe's
   `execTransactionFromModule` is the only authority check on the inner
   call.

## Compilation gotchas observed

- Foundry's compiler-lint complaint about non-SCREAMING_SNAKE_CASE
  immutables is intentionally ignored — interface consistency with the
  sister repo (`safe()`, `target()`, `asset()` getters) outweighs the
  style preference.
- Aave V3 USDC AToken address changed in past upgrades; pinned to the
  current AToken (`getReserveData(USDC).aTokenAddress`) at `FORK_BLOCK`.
- Mainnet USDT requires `safeIncreaseAllowance`-style reset-to-zero, which
  the deposit module bakes in.

## Open items

- **Lido claim module.** Withdrawal claim is intentionally out of the
  initial test scope because Lido oracle finalisation is multi-day off-chain.
  A `LidoStEthClaimModule` can be added later as a thin wrapper around
  `WithdrawalQueue.claimWithdrawals(ids, hints)` with the Safe as recipient.
- **Permit / Permit2 deposit path.** USDC and DAI support EIP-2612; a
  combined `permit + supply` deposit module could eliminate the
  `approve → re-zero` sequence. Deferred.
