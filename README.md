# Toxic Arbitrage Drain Guard

Protocol-grade Drosera trap that distinguishes healthy arbitrage from persistent, extractive mispricing.

Critical response requires evidence beyond a single price divergence: a stale oracle, repeated profitable window, reserve loss, or liquidity collapse. A one-sample divergence is alert-only.

Hardening includes fixed sample semantics, manual non-reverting decoding, explicit read failure alerts, idempotent response handling, target validation, and verified containment through new-risk pause, conservative-oracle mode, and close-only mode.

## Detection and response boundary

- A single price divergence is alert-only.
- Persistent divergence beyond fees and safety buffer is actionable.
- Stale oracle plus market movement is actionable.
- Reserve extraction during divergence is actionable.
- Liquidity collapse during divergence is actionable.

This avoids blocking healthy one-block arbitrage while containing repeated extraction caused by stale or manipulable protocol pricing.

## Trust and deployment assumptions

The adapter must provide conservative, consistently scaled prices and bounded aggregate metrics. The response must be pre-authorized by the market. Production deployments should configure per-market thresholds instead of relying on the demo constants.

Keep repayments, healthy withdrawals, and position closing available where the protected protocol supports granular controls.

```bash
forge test
forge test --fuzz-runs 5000
forge build --sizes
```
