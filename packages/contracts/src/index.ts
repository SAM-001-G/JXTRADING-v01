export * from "./db";

export type AccountType = "demo" | "real";

export interface WorkerHealth {
  service: "jxtrading-worker";
  status: "healthy" | "degraded";
  mode: "foundation-only" | "execution";
  tradingEnabled: boolean;
  timestamp: string;
}

export interface RiskLimits {
  maxStake: number;
  maxDailyLoss: number;
  maxOpenPositions: number;
  stopOnDisconnect: boolean;
}
