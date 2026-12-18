"use client";

import React, { useState } from "react";
import {
  Check,
  ChevronDown,
  ChevronUp,
  CreditCard,
  Percent,
  ShieldCheck,
  Smartphone,
  KeyRound,
  Zap,
} from "lucide-react";
import { Badge } from "@/components/ui/Badge";

export function PaymentMethodsGuideTab() {
  const [isCredentialsOpen, setIsCredentialsOpen] = useState(true);

  return (
    <div className="space-y-6">
      {/* Policy Highlights Banner Grid */}
      <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
        {/* 1. Instant Verification */}
        <div className="p-5 rounded-2xl bg-surface border border-line flex items-start gap-3.5">
          <div className="w-10 h-10 rounded-2xl bg-success-light text-success border border-success/20 flex items-center justify-center shrink-0">
            <Zap className="w-5 h-5" />
          </div>
          <div>
            <h4 className="text-sm font-semibold text-fg">Instant Clearance</h4>
            <p className="text-xs text-fg-muted mt-1 leading-relaxed">
              Payments via bKash Sandbox and SSLCommerz Sandbox reconcile and clear dues
              immediately in the student ledger.
            </p>
          </div>
        </div>

        {/* 2. 0% Surcharge */}
        <div className="p-5 rounded-2xl bg-surface border border-line flex items-start gap-3.5">
          <div className="w-10 h-10 rounded-2xl bg-brand-soft text-brand border border-brand/20 flex items-center justify-center shrink-0">
            <Percent className="w-5 h-5" />
          </div>
          <div>
            <h4 className="text-sm font-semibold text-fg">0% Gateway Surcharge</h4>
            <p className="text-xs text-fg-muted mt-1 leading-relaxed">
              UniCampus covers 100% of gateway processing commissions. Students pay the
              exact tuition balance without hidden charges.
            </p>
          </div>
        </div>

        {/* 3. Secure Protocol */}
        <div className="p-5 rounded-2xl bg-surface border border-line flex items-start gap-3.5">
          <div className="w-10 h-10 rounded-2xl bg-surface-2 text-fg border border-line flex items-center justify-center shrink-0">
            <ShieldCheck className="w-5 h-5 text-brand" />
          </div>
          <div>
            <h4 className="text-sm font-semibold text-fg">256-bit TLS Encrypted</h4>
            <p className="text-xs text-fg-muted mt-1 leading-relaxed">
              Regulated by Bangladesh Bank National Payment Switch guidelines with PCI-DSS
              Level 1 tokenized transactions.
            </p>
          </div>
        </div>
      </div>

      {/* Gateway Cards Grid */}
      <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
        {/* Gateway 1: bKash Tokenized Checkout */}
        <div className="rounded-2xl border border-line bg-surface overflow-hidden flex flex-col justify-between">
          <div className="p-5 space-y-4">
            <div className="flex items-center justify-between">
              <div className="flex items-center gap-2.5">
                <div className="w-9 h-9 rounded-xl bg-[#E2136E]/10 border border-[#E2136E]/20 flex items-center justify-center text-[#E2136E]">
                  <Smartphone className="w-5 h-5" />
                </div>
                <div>
                  <h3 className="text-base font-semibold text-fg tracking-tight">
                    bKash Tokenized Checkout
                  </h3>
                  <p className="text-xs text-fg-muted">Direct Mobile Financial Service</p>
                </div>
              </div>
              <Badge variant="brand" appearance="soft">
                Sandbox v1.2
              </Badge>
            </div>

            <p className="text-xs text-fg-muted leading-relaxed">
              Pay quickly using your bKash mobile wallet. Supports instantaneous OTP
              validation and PIN-authorized payment processing directly integrated into the
              university finance portal.
            </p>

            <div className="space-y-2 text-xs">
              <div className="flex items-center gap-2 text-fg">
                <Check className="w-4 h-4 text-success" />
                <span>One-time password (OTP) two-factor authentication</span>
              </div>
              <div className="flex items-center gap-2 text-fg">
                <Check className="w-4 h-4 text-success" />
                <span>Automatic official digital receipt generation</span>
              </div>
              <div className="flex items-center gap-2 text-fg">
                <Check className="w-4 h-4 text-success" />
                <span>Full support for partial and installment payments</span>
              </div>
            </div>
          </div>

          <div className="p-4 bg-surface-2 border-t border-line flex items-center justify-between text-xs text-fg-muted">
            <span>Settlement: Real-time</span>
            <span className="font-medium text-fg">Max Limit: ৳150,000 / txn</span>
          </div>
        </div>

        {/* Gateway 2: SSLCommerz Multi-Channel Gateway */}
        <div className="rounded-2xl border border-line bg-surface overflow-hidden flex flex-col justify-between">
          <div className="p-5 space-y-4">
            <div className="flex items-center justify-between">
              <div className="flex items-center gap-2.5">
                <div className="w-9 h-9 rounded-xl bg-brand-soft border border-brand/20 flex items-center justify-center text-brand">
                  <CreditCard className="w-5 h-5" />
                </div>
                <div>
                  <h3 className="text-base font-semibold text-fg tracking-tight">
                    SSLCommerz Multi-Channel
                  </h3>
                  <p className="text-xs text-fg-muted">
                    Cards, Mobile Wallets &amp; Internet Banking
                  </p>
                </div>
              </div>
              <Badge variant="brand" appearance="soft">
                Sandbox v4
              </Badge>
            </div>

            <p className="text-xs text-fg-muted leading-relaxed">
              Bangladesh&apos;s largest payment gateway aggregator supporting Visa,
              Mastercard, American Express, Nagad, Rocket, Upay, and 12+ Internet Banking
              channels.
            </p>

            <div className="space-y-2 text-xs">
              <div className="flex items-center gap-2 text-fg">
                <Check className="w-4 h-4 text-success" />
                <span>International and local Visa &amp; Mastercard debit/credit cards</span>
              </div>
              <div className="flex items-center gap-2 text-fg">
                <Check className="w-4 h-4 text-success" />
                <span>Nagad, Dutch-Bangla Rocket &amp; UCB Upay channels</span>
              </div>
              <div className="flex items-center gap-2 text-fg">
                <Check className="w-4 h-4 text-success" />
                <span>BRAC Bank, City Bank, DBBL, and EBL Net Banking</span>
              </div>
            </div>
          </div>

          <div className="p-4 bg-surface-2 border-t border-line flex items-center justify-between text-xs text-fg-muted">
            <span>Settlement: Real-time</span>
            <span className="font-medium text-fg">Max Limit: ৳500,000 / txn</span>
          </div>
        </div>
      </div>

      {/* Collapsible Sandbox Test Credentials Helper Card */}
      <div className="rounded-2xl border border-brand/30 bg-surface overflow-hidden">
        <button
          type="button"
          onClick={() => setIsCredentialsOpen(!isCredentialsOpen)}
          className="w-full p-4 bg-brand-soft/40 border-b border-brand/20 flex items-center justify-between text-left cursor-pointer hover:bg-brand-soft/60 transition-colors"
        >
          <div className="flex items-center gap-2.5">
            <KeyRound className="w-4 h-4 text-brand" />
            <div>
              <h4 className="text-sm font-semibold text-fg">
                Sandbox Test Credentials &amp; Verification Keys
              </h4>
              <p className="text-xs text-fg-muted">
                Use these test values in local development and sandbox payment modal testing.
              </p>
            </div>
          </div>
          <div className="w-8 h-8 rounded-xl bg-surface border border-line flex items-center justify-center text-fg-muted">
            {isCredentialsOpen ? (
              <ChevronUp className="w-4 h-4" />
            ) : (
              <ChevronDown className="w-4 h-4" />
            )}
          </div>
        </button>

        {isCredentialsOpen && (
          <div className="p-5 bg-surface text-xs">
            <div className="p-4 rounded-xl border border-line bg-surface-2/40 space-y-2.5">
              <div className="flex items-center justify-between">
                <span className="font-semibold text-fg">Moneybag Sandbox Hosted Checkout</span>
                <Badge variant="brand" appearance="soft" className="text-[10px]">
                  API v2 Sandbox
                </Badge>
              </div>
              <p className="text-fg-muted leading-relaxed">
                Click <strong>Pay via Moneybag</strong> on any unpaid invoice to open
                Moneybag&apos;s hosted sandbox checkout page. You can test Cards, MFS
                (bKash / Nagad / Rocket), or Net Banking directly on Moneybag&apos;s
                sandbox UI. UniCampus verifies the transaction server-side before issuing
                your official receipt.
              </p>
            </div>
          </div>
        )}
      </div>
    </div>
  );
}
