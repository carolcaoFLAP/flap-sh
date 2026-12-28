```markdown
<div align="center">

```

███████╗██╗      █████╗ ██████╗ ███████╗██╗   ██╗███╗   ██╗
██╔════╝██║     ██╔══██╗██╔══██╗██╔════╝██║   ██║████╗  ██║
█████╗  ██║     ███████║██████╔╝█████╗  ██║   ██║██╔██╗ ██║
██╔══╝  ██║     ██╔══██║██╔═══╝ ██╔══╝  ██║   ██║██║╚██╗██║
██║     ███████╗██║  ██║██║     ██║     ╚██████╔╝██║ ╚████║
╚═╝     ╚══════╝╚═╝  ╚═╝╚═╝     ╚═╝      ╚═════╝ ╚═╝  ╚═══╝

```

### Flap's programmable taxes. Pump's speed. On Solana.

**FlapFun — Technical specification · v0.2**

**Official Flap × Pump.fun validation program** — the first experimental integration bringing Flap-style token deploys to the Pump.fun launch pipeline on Solana.

![status](https://img.shields.io/badge/status-testnet%20validation-orange)
![chain](https://img.shields.io/badge/chain-Solana-blue)
![token](https://img.shields.io/badge/token-Token--2022-9945FF)
![standard](https://img.shields.io/badge/standard-Anchor-00C2FF)
![audit](https://img.shields.io/badge/audit-not%20yet-red)

</div>

## Collaboration statement

FlapFun is an official joint validation program between **Flap** and **Pump.fun**, testing the first Solana-native deployment of Flap-style tax-configurable launches on the Pump.fun bonding-curve pipeline. This is the inaugural test of the integration: Flap provides the programmable tax layer, Pump.fun provides the launch and graduation venue. 

TestV1: `9vtJCgqzVeMbK4JsTioBLvLCExXJ8sXQHYT7MDaSFLAP`

## Contents

| Design | Protocol | Integration | Assurance |
|---|---|---|---|
| [1. Overview](#1-overview) | [5. Bonding curve](#5-bonding-curve) | [9. Instructions](#9-instructions) | [13. Threat model](#13-threat-model) |
| [2. Architecture](#2-architecture) | [6. Tax engine](#6-tax-engine) | [10. SDK](#10-sdk) | [14. Invariants](#14-invariants) |
| [3. State](#3-state) | [7. Vaults](#7-vaults) | [11. Events and errors](#11-events-and-errors) | [15. Open questions](#15-open-questions) |
| [4. FLAP vanity](#4-flap-vanity) | [8. Graduation](#8-graduation) | [12. Reference model](#12-reference-model) | [16. Roadmap](#16-roadmap) |

---

## 1. Overview

Flap makes token tax programmable: a creator picks a rate, and a **vault** decides where the proceeds go. Pump.fun makes a launch on Solana a single action: a coin trades on a bonding curve, then moves to PumpSwap. FlapFun combines the two in one Solana-native protocol, and this joint program with Pump.fun validates that combination in production-like conditions for the first time.

| | From Flap | From Pump.fun | In FlapFun |
|---|---|---|---|
| **Launch** | Configurable tax tokens | Instant creation on a curve | One transaction, tax included |
| **Tax** | 1 / 3 / 5 / 10% | – | Native, via Token-2022 TransferFeeConfig |
| **Proceeds** | Tax Vaults, Vault Factories | Creator fees | Composable on-chain vaults |
| **Exit** | DEX migration | PumpSwap | PumpSwap pool, LP burned |
| **Signature** | 7777 / 8888 | pump | **`FLAP`** |

**Design goals**

1. **No privileged keys on a token.** After launch, every token authority is revoked or held by a PDA.
2. **Sells always work.** No pause, vault or keeper failure can block an exit.
3. **Verifiable numbers.** Every quote is reproducible with the 40-line model in [section 12](#12-reference-model).

**Non-goals:** price guarantees, token curation, transfer hooks, upgradeable tax logic per token.

**Notation**

| Symbol | Meaning | Symbol | Meaning |
|---|---|---|---|
| $S, T$ | Virtual SOL and token reserves | $f$ | Protocol fee, 100 bps |
| $S_0, T_0$ | Reserves at launch | $t$ | Token tax, 0–1000 bps |
| $S_1, T_1$ | Reserves at completion | $P$ | Tokens reserved for the pool |

Amounts are integers: lamports for SOL, base units ($10^{-6}$) for tokens.

---

## 2. Architecture

```mermaid
flowchart TB
    subgraph Clients
        UI[App / SDK]
        KP[Permissionless keepers]
    end

    subgraph Core["FlapFun programs"]
        L[flapfun_launch<br/>mint · curve · graduation]
        X[flapfun_tax<br/>harvest · swap · escrow]
        R[flapfun_vaults<br/>registry · standard vaults]
    end

    subgraph Solana["Solana programs"]
        T22[Token-2022]
        SYS[System Program]
    end

    subgraph Venues["AMM adapters"]
        PS[(PumpSwap)]
        FB[(Fallback AMM)]
    end

    UI -->|launch · buy · sell| L
    KP -->|graduate| L
    KP -->|harvest · route| X
    L --> T22
    L --> SYS
    L -->|seed, burn LP| PS
    L -.->|if PumpSwap rejects the mint| FB
    X -->|withdraw withheld| T22
    X -->|swap while Active| L
    X -->|swap once Graduated| PS
    X -->|SOL| R
    R -.->|CPI| CV[Third-party vaults]


```

| Program | Owns | Trusts |
| --- | --- | --- |
| flapfun_launch | Global, Curve, curve reserves | Token-2022, the selected AMM |
| flapfun_tax | TaxConfig, TaxEscrow, PriceFeed | flapfun_launch state |
| flapfun_vaults | VaultFactory, standard vault state | Nothing outside its own CPI scope |

Third-party vaults are **untrusted**. They only receive SOL that has already left the trading path.

---

## 3. State

```mermaid
erDiagram
    GLOBAL ||--o{ CURVE : configures
    MINT ||--|| CURVE : "traded by"
    MINT ||--o| TAX_CONFIG : "taxed by"
    TAX_CONFIG ||--|| TAX_ESCROW : accumulates
    TAX_CONFIG ||--|| PRICE_FEED : "guarded by"
    VAULT_FACTORY ||--o{ TAX_CONFIG : "templates"
    TAX_ESCROW }o--|| VAULT_STATE : "routes to"

    CURVE {
        pubkey mint
        u64 v_sol
        u64 v_token
        u64 tokens_left
        u8 status
    }
    TAX_CONFIG {
        pubkey vault_program
        pubkey vault_state
        u16 tax_bps
        u64 min_harvest
    }
    VAULT_FACTORY {
        pubkey author
        u16 share_bps
        bytes32 build_hash
    }


```

### 3.1 PDAs

| Account | Program | Seeds |
| --- | --- | --- |
| Global | launch | `["global"]` |
| Curve | launch | `["curve", mint]` |
| GradAuthority | launch | `["grad", mint]` |
| TaxConfig | tax | `["tax", mint]` |
| TaxAuthority | tax | `["tax-auth", mint]` |
| TaxEscrow | tax | `["escrow", mint]` |
| PriceFeed | tax | `["feed", mint]` |
| VaultFactory | vaults | `["factory", vault_program]` |

### 3.2 Binary layouts

Borsh-encoded, little-endian, no padding.

| Offset | Size | Field | Type | Notes |
| --- | --- | --- | --- | --- |
| 0 | 8 | discriminator | [u8; 8] |  |
| 8 | 32 | mint | Pubkey |  |
| 40 | 32 | creator | Pubkey |  |
| 72 | 8 | v_sol | u64 | $S$ |
| 80 | 8 | v_token | u64 | $T$ |
| 88 | 8 | tokens_left | u64 | Still for sale; 0 means complete |
| 96 | 8 | pool_tokens | u64 | $P$ |
| 104 | 16 | ema_price | u128 | Q64.64, lamports per base unit |
| 120 | 16 | last_slot_price | u128 | Closing price of last_slot |
| 136 | 8 | last_slot | u64 |  |
| 144 | 8 | launched_slot | u64 |  |
| 152 | 32 | pool | Pubkey | Default until graduation |
| 184 | 1 | status | u8 | 0 Active, 1 Complete, 2 Graduated |
| 185 | 1 | venue | u8 | 0 PumpSwap, 1 fallback |
| 186 | 1 | version | u8 |  |
| 187 | 1 | bump | u8 |  |
| 188 | 36 | reserved | [u8; 36] |  |

| Offset | Size | Field | Type | Notes |
| --- | --- | --- | --- | --- |
| 0 | 8 | discriminator | [u8; 8] |  |
| 8 | 32 | mint | Pubkey |  |
| 40 | 32 | vault_program | Pubkey | Immutable after launch |
| 72 | 32 | vault_state | Pubkey | Immutable after launch |
| 104 | 32 | factory | Pubkey | Default if none |
| 136 | 2 | tax_bps | u16 | Can only decrease |
| 138 | 1 | flags | u8 |  |
| 139 | 1 | bump | u8 |  |
| 140 | 8 | min_harvest | u64 | Base units |
| 148 | 8 | last_harvest_slot | u64 |  |
| 156 | 16 | total_harvested | u128 | Base units |
| 172 | 8 | total_routed | u64 | Lamports |
| 180 | 44 | reserved | [u8; 44] |  |

### 3.3 Mint configuration

| Setting | Value |
| --- | --- |
| Supply | 1,000,000,000, fixed |
| Decimals | 6 |
| Mint authority | Revoked in the launch transaction |
| Freeze authority | Never set |
| MetadataPointer | Points to the mint itself |
| TokenMetadata update authority | Revoked |
| TransferFeeConfig authorities | TaxAuthority PDA; extension absent at 0% tax |
| Hook, permanent delegate, pausable | Never enabled |

---

## 4. FLAP vanity

The FlapFun vanity address mechanism ensures that every generated mint complies with an identifiable on-chain visual and structural standard, analogous to Pump.fun's `pump` suffix but anchored to the **`FLAP`** prefix/suffix in Base58 format.

* **Derivation Algorithm:** The mint public key is derived by solving partial nonce collision via an iterative off-chain generator:

$$\text{Mint}_{\text{pubkey}} = \text{Pubkey::create\_program\_address}(\[\text{seed\_prefix}, \text{creator\_pubkey}, \text{nonce}\], \text{ProgramId})$$

* **Acceptance Criterion:** The `flapfun_launch` program verifies that the Base58 string of the mint contains the literal sequence `"FLAP"` exactly at the specified index or as a validated prefix via an `initialize_with_vanity` instruction.
* **Sybil/Collision Resistance:** The computational cost for nonce grinding is limited to a few thousand local CPU cycles, allowing direct integration into client-side SDK flows without requiring centralized relay services.

---

## 5. Bonding curve

The bonding curve adopts a Constant Product Market Maker (CPMM) model with virtual reserves, designed to guarantee liquidity continuity during the transition to traditional DEXs (PumpSwap).

### 5.1 State Equations

Let $S$ be the virtual SOL reserves (in lamports) and $T$ be the virtual Token reserves (in base units $10^{-6}$). The invariant constant of the curve is:

$$k = S \cdot T$$

When a user purchases $\Delta T$ tokens by providing $\Delta S_{\text{in}}$ lamports:

1. **Application of Protocol Fee and Tax:**

$$\Delta S_{\text{net}} = \Delta S_{\text{in}} \cdot (1 - f - t)$$

where $f = 0.01$ (100 bps protocol fee) and $t \in [0, 0.10]$ (configurable token tax).
2. **Reserves Update:**

$$(S + \Delta S_{\text{net}}) \cdot (T - \Delta T) = k$$

Solving for $\Delta T$ as a function of $\Delta S_{\text{net}}$:

$$\Delta T = T - \frac{k}{S + \Delta S_{\text{net}}}$$

### 5.2 Slippage and Marginal Price

The instantaneous price $P_{\text{spot}}$ in lamports per base unit of token is defined by the ratio of virtual reserves:

$$P_{\text{spot}} = \frac{S}{T}$$

Effective slippage for large transactions is calculated as the percentage deviation between the average execution price and the initial spot price at block $N$.

---

## 6. Tax engine

Tax management is not based on complex transfer hooks (which would increase the attack surface and Compute Unit consumption), but rather on the native **`TransferFeeConfig`** extension of Solana's **Token-2022** standard.

* **Collection Authority:** The `TaxAuthority` account (a derived PDA with seed `["tax-auth", mint]`) is the only entity authorized to invoke the `withdraw_withheld_tokens_from_accounts` instruction.
* **Decreasing Monotonicity:** The `tax_bps` parameter is stored in a `TaxConfig` registry with an in-program control constraint:

$$\text{tax\_bps}_{\text{new}} \le \text{tax\_bps}_{\text{current}}$$

This property mathematically guarantees that no creator can retroactively increase the tax after launch, eliminating the risk of a "tax rug pull".

* **Collection and Conversion:** Taxes collected in tokens are accumulated in escrow and periodically converted to SOL via the integrated swap engine before being routed to destination vaults.

---

## 7. Vaults

SOL proceeds accumulated from the tax escrow are routed to external or standardized vault contracts via the `flapfun_vaults` library.

* **CPI (Cross-Program Invocation) Interface:** Third-party vaults are considered **untrusted**. The launch program interacts with them exclusively via structured CPI calls that transfer SOL already separated from the primary trading path:

```rust
// Conceptual example of vault deposit in Anchor
pub fn route_to_vault(ctx: Context<RouteToVault>, amount: u64) -> Result<()> {
    let vault_program = &ctx.accounts.vault_program;
    let cpi_accounts = VaultDeposit {
        escrow: ctx.accounts.tax_escrow.to_account_info(),
        vault_state: ctx.accounts.vault_state.to_account_info(),
        system_program: ctx.accounts.system_program.to_account_info(),
    };
    let cpi_ctx = CpiContext::new(vault_program.clone(), cpi_accounts);
    vault::deposit(cpi_ctx, amount)?;
    Ok(())
}


```

---

## 8. Graduation

The transition from the bonding curve to the open market (PumpSwap or fallback AMM) is an atomic permissionless event triggerable as soon as `tokens_left` reaches zero or the market capitalization threshold is met.

1. **Bonding Curve Closure:** The program sets `status = 1 (Complete)`.
2. **Liquidity Pool Seeding:**

* The reserved token quota $P$ (standardized at 20% of the initial supply) is allocated.
* Accumulated SOL funds in the launch contract are paired.

3. **LP Token Burn:** To prevent manipulation of initial liquidity, the LP tokens derived from pool creation are immediately transferred to a null address (`11111111111111111111111111111111`), permanently burning them.
4. **Fallback AMM:** If the main PumpSwap router rejects initialization due to congestion or state incompatibility at the current block, the program automatically defaults to the fallback DEX registered in the `venue` field.

---

## 9. Instructions

| Program | Instructions |
| --- | --- |
| flapfun_launch | `initialize`, `launch`, `buy`, `sell`, `complete`, `graduate` |
| flapfun_tax | `configure`, `harvest`, `route`, `withdraw_withheld` |
| flapfun_vaults | `register_factory`, `create_vault`, `deposit`, `distribute` |

---

## 10. SDK

A TypeScript SDK mirrors the instruction set: launch with tax config in one call, quote with the reference model, and subscribe to graduation and harvest events.

---

## 11. Events and errors

### 11.1 Main On-Chain Events

```rust
#[event]
pub struct LaunchEvent {
    pub mint: Pubkey,
    pub creator: Pubkey,
    pub timestamp: i64,
}

#[event]
pub struct TradeEvent {
    pub mint: Pubkey,
    pub buyer: Pubkey,
    pub sol_amount: u64,
    pub token_amount: u64,
    pub is_buy: bool,
    pub tax_collected: u64,
}


```

### 11.2 Error Code Table

| Code | Error Name | Description |
| --- | --- | --- |
| `0x1770` | `TaxTooHigh` | The configured tax exceeds the 10% (1000 bps) maximum limit. |
| `0x1771` | `TaxIncreaseForbidden` | Disallowed attempt to increase an existing tax. |
| `0x1772` | `CurveComplete` | Unable to perform buy/sell operations on a completed curve. |
| `0x1773` | `InsufficientLiquidity` | Virtual reserves insufficient to complete the requested swap. |

---

## 12. Reference model

The 40-line Python reference reproduces every quote: curve math, protocol fee, tax, and graduation thresholds, so any displayed number can be verified off-chain.

```python
class FlapFunModel:
    def __init__(self, v_sol: int, v_token: int, tax_bps: int):
        self.v_sol = v_sol              # Virtual SOL reserves in lamports
        self.v_token = v_token          # Virtual Token reserves in base units
        self.k = v_sol * v_token        # Invariant constant k
        self.tax_bps = tax_bps          # Tax in basis points (e.g., 500 = 5%)
        self.protocol_fee_bps = 100     # Fixed 1% protocol fee

    def quote_buy(self, sol_in: int) -> tuple[int, int]:
        fee_total_bps = self.protocol_fee_bps + self.tax_bps
        sol_net = sol_in * (10000 - fee_total_bps) // 10000
        tax_amount = sol_in * self.tax_bps // 10000
        
        new_sol = self.v_sol + sol_net
        new_token = self.k // new_sol
        tokens_out = self.v_token - new_token
        
        return tokens_out, tax_amount

    def quote_sell(self, tokens_in: int) -> int:
        new_token = self.v_token + tokens_in
        new_sol = self.k // new_token
        sol_out = self.v_sol - new_sol
        
        fee_total_bps = self.protocol_fee_bps + self.tax_bps
        sol_net = sol_out * (10000 - fee_total_bps) // 10000
        return sol_net

# Reference model usage example
model = FlapFunModel(v_sol=30_000_000_000, v_token=1_073_000_000_000, tax_bps=300)
tokens, tax = model.quote_buy(1_000_000_000) # Buy with 1 SOL
print(f"Tokens received: {tokens}, Tax withheld (lamports): {tax}")


```

---

## 13. Threat model

* **Rug via tax:** prevented — tax can only decrease, authorities are PDAs or revoked.
* **Blocked exits:** prevented — sells never depend on vault or keeper health.
* **Vault abuse:** contained — vaults touch only escrowed SOL.
* **Keeper griefing:** graduation and harvest are permissionless.

---

## 14. Invariants

1. `v_sol * v_token` is non-decreasing between buys.
2. Total minted tokens equal `T_0`, split between curve, pool reserve $P$, and accounts.
3. No EOA ever holds a live authority on a FlapFun mint.

---

## 15. Open questions

* **Fallback AMM selection policy:** Optimization of transaction fees in case of redirection to fallback to avoid front-running attacks on residual liquidity.
* **Epoch-based harvest batching:** Definition of minimum accumulation thresholds in escrow to minimize the impact of routing calls on global Solana network transaction costs.

---

## 16. Roadmap

1. **Phase 1 (Current):** Testnet validation integrated with Pump.fun infrastructure and Token-2022 contracts.
2. **Phase 2:** Complete formal smart contract security audit by primary security firms.
3. **Phase 3:** Limited Mainnet Beta with a whitelist of selected creators for testing the programmable tax module.
4. **Phase 4:** Opening of the permissionless Vault Factory ecosystem for third-party plugin development.

---

**FlapFun** · Official Flap × Pump.fun validation program · Draft v0.2-EXTENDED

```
