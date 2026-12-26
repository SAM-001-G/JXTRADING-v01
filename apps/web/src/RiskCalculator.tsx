import { useMemo, useState } from "react";

const money = (value: number) => new Intl.NumberFormat("en-US", {
  style: "currency", currency: "USD", maximumFractionDigits: 2
}).format(Number.isFinite(value) ? value : 0);

export default function RiskCalculator() {
  const [balance, setBalance] = useState("1000");
  const [riskPct, setRiskPct] = useState("1");
  const [dailyPct, setDailyPct] = useState("3");
  const [payoutPct, setPayoutPct] = useState("85");
  const [losses, setLosses] = useState("5");

  const result = useMemo(() => {
    const b = Math.max(0, Number(balance) || 0);
    const r = Math.min(100, Math.max(0, Number(riskPct) || 0));
    const d = Math.min(100, Math.max(0, Number(dailyPct) || 0));
    const p = Math.max(0, Number(payoutPct) || 0);
    const n = Math.min(100, Math.max(0, Math.floor(Number(losses) || 0)));
    const perTrade = b * r / 100;
    const dailyStop = b * d / 100;
    return {
      perTrade,
      dailyStop,
      lossStreak: perTrade * n,
      tradesToStop: perTrade > 0 ? Math.floor(dailyStop / perTrade) : 0,
      breakeven: p > 0 ? 100 / (100 + p) * 100 : 100
    };
  }, [balance, riskPct, dailyPct, payoutPct, losses]);

  return <section className="tool-panel">
    <div className="tool-heading"><div><span className="eyebrow lime">POSITION & EXPOSURE</span><h2>Risk calculator</h2><p>Model exposure limits before placing a trade. This calculator does not connect to Deriv or place orders.</p></div><span className="module-status">LOCAL CALCULATION</span></div>
    <div className="risk-layout">
      <div className="risk-inputs">
        <label>Account balance (USD)<input inputMode="decimal" value={balance} onChange={e => setBalance(e.target.value)} /></label>
        <label>Risk per trade (%)<input inputMode="decimal" value={riskPct} onChange={e => setRiskPct(e.target.value)} /></label>
        <label>Daily loss limit (%)<input inputMode="decimal" value={dailyPct} onChange={e => setDailyPct(e.target.value)} /></label>
        <label>Net payout (%)<input inputMode="decimal" value={payoutPct} onChange={e => setPayoutPct(e.target.value)} /></label>
        <label>Consecutive losses to model<input inputMode="numeric" value={losses} onChange={e => setLosses(e.target.value)} /></label>
      </div>
      <div className="risk-results">
        <div className="result-card"><span>MAX RISK / TRADE</span><strong>{money(result.perTrade)}</strong><small>{riskPct || "0"}% of balance</small></div>
        <div className="result-card"><span>DAILY LOSS CAP</span><strong>{money(result.dailyStop)}</strong><small>{dailyPct || "0"}% of balance</small></div>
        <div className="result-card"><span>MODELLED LOSS STREAK</span><strong>{money(result.lossStreak)}</strong><small>{losses || "0"} consecutive losses at fixed risk</small></div>
        <div className="result-card"><span>BREAKEVEN WIN RATE</span><strong>{result.breakeven.toFixed(1)}%</strong><small>At the entered net payout; excludes fees and slippage</small></div>
        <div className="result-note"><b>{result.tradesToStop}</b> full-risk losing trades fit within the daily loss cap, before any balance changes or other exposure.</div>
      </div>
    </div>
    <p className="tool-disclaimer">Risk figures are planning estimates, not guarantees. Actual contract payout, stake rules and execution outcomes may differ. Start with a Deriv demo account.</p>
  </section>;
}
