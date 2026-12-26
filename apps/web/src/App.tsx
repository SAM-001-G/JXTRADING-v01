import { useState } from "react";
import RiskCalculator from "./RiskCalculator";

const modules = [
  ["Bot Builder", "Build rule-based strategies with a visual editor.", "IN DEVELOPMENT"],
  ["Manual Trader", "Place and manage trades with controlled execution.", "IN DEVELOPMENT"],
  ["Bulk Trader", "Configure multi-market trade batches.", "PLANNED"],
  ["Analysis Tool", "Inspect market and tick statistics.", "PLANNED"],
  ["Charts", "Monitor market movement and price action.", "PLANNED"],
  ["Copy Trader", "Manage strategy-following subscriptions.", "PLANNED"],
  ["Risk Calculator", "Model stake, exposure and loss limits.", "AVAILABLE"],
  ["AI Scanner", "Explore market data with transparent analytics.", "PLANNED"],
  ["Auto Trader", "Run approved strategies through cloud workers.", "LOCKED"]
] as const;

export default function App() {
  const [activeModule, setActiveModule] = useState<string | null>(null);
  return <main className="shell">
    <aside className="sidebar">
      <a className="brand" href="#" onClick={() => setActiveModule(null)}><span className="brand-mark">JX</span><span>JXTRADING<small>TRADING WORKSPACE</small></span></a>
      <div className="nav-label">WORKSPACE</div>
      <button className={activeModule ? "nav" : "nav active"} onClick={() => setActiveModule(null)}>Overview</button>
      <a className="nav" href="#modules" onClick={() => setActiveModule(null)}>Trading modules</a>
      <div className="sidebar-bottom"><span className="status-dot" /> SYSTEM FOUNDATION <small>v0.1.1</small></div>
    </aside>
    <section className="content">
      <header><div><span className="eyebrow">DERIV TRADING PLATFORM</span><h1>Trading workspace</h1><p>One workspace. Connected tools. Controlled execution.</p></div><div className="account-pill"><span className="status-dot" /> DEMO ACCOUNT <b>Not connected</b></div></header>
      {activeModule === "Risk Calculator" ? <><button className="back-link" onClick={() => setActiveModule(null)}>← BACK TO OVERVIEW</button><RiskCalculator /></> : <>
        <section className="hero" id="overview">
          <div><span className="eyebrow lime">JXTRADING / V01</span><h2>Trade with<br/><em>discipline.</em></h2><p>Your trading tools, analysis and automated strategies will live here. Connect a Deriv account to begin when account integration is ready.</p><button disabled>CONNECT DERIV ACCOUNT <span>↗</span></button></div>
          <div className="hero-art" aria-hidden="true"><div className="orbit orbit-one"/><div className="orbit orbit-two"/><div className="core">JX<span>●</span></div><div className="art-tag">MARKET SYSTEMS<br/><b>01 / 09</b></div></div>
        </section>
        <div className="section-heading" id="modules"><div><span className="eyebrow">PLATFORM</span><h2>Trading modules</h2></div><span className="muted">FOUNDATION BUILD · 09 MODULES</span></div>
        <div className="module-grid">{modules.map(([name, desc, status], i) => <button className="module module-button" key={name} onClick={() => name === "Risk Calculator" ? setActiveModule(name) : undefined} disabled={name !== "Risk Calculator"}><div className="module-top"><span className="module-index">0{i + 1}</span><span className={status === "AVAILABLE" ? "module-status available" : "module-status"}>{status}</span></div><h3>{name}</h3><p>{desc}</p><span className="module-arrow">↗</span></button>)}</div>
      </>}
      <footer><span>JXTRADING <b>V01</b></span><span>DERIV INTEGRATION · NOT YET CONNECTED</span></footer>
    </section>
  </main>;
}
