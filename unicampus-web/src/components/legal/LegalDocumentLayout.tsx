import React from "react";
import Link from "next/link";
import { ArrowLeft } from "lucide-react";

export interface LegalSection {
  title: string;
  body: string;
  bullets?: string[];
}

interface LegalDocumentLayoutProps {
  activeDoc: "privacy" | "terms";
  title: string;
  subtitle: string;
  lastUpdated: string;
  sections: LegalSection[];
}

export function LegalDocumentLayout({
  activeDoc,
  title,
  subtitle,
  lastUpdated,
  sections,
}: LegalDocumentLayoutProps) {
  return (
    <div className="min-h-dvh flex flex-col bg-canvas text-fg">
      <header className="sticky top-0 z-30 bg-surface/90 backdrop-blur-md border-b border-line">
        <div className="max-w-[760px] w-full mx-auto px-4 sm:px-6 h-16 flex items-center justify-between gap-3">
          <Link
            href="/"
            className="inline-flex items-center gap-2.5 min-h-[44px] shrink-0"
          >
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img
              src="/images/unicampus_logo.png"
              alt="UniCampus"
              className="w-8 h-8 rounded-lg object-contain"
            />
            <span className="text-sm font-semibold text-fg tracking-tight">
              UniCampus
            </span>
          </Link>

          <nav
            aria-label="Legal documents"
            className="inline-flex items-center p-1 rounded-xl bg-surface-2 border border-line"
          >
            <Link
              href="/privacy"
              className={`min-h-[36px] px-3 rounded-lg text-xs font-semibold inline-flex items-center transition-colors ${
                activeDoc === "privacy"
                  ? "bg-surface text-fg border border-line shadow-2xs"
                  : "text-fg-muted hover:text-fg"
              }`}
            >
              Privacy
            </Link>
            <Link
              href="/terms"
              className={`min-h-[36px] px-3 rounded-lg text-xs font-semibold inline-flex items-center transition-colors ${
                activeDoc === "terms"
                  ? "bg-surface text-fg border border-line shadow-2xs"
                  : "text-fg-muted hover:text-fg"
              }`}
            >
              Terms
            </Link>
          </nav>

          <Link
            href="/login"
            className="min-h-[44px] px-3.5 rounded-xl bg-surface border border-line hover:border-brand text-xs font-semibold text-fg inline-flex items-center transition-colors shrink-0"
          >
            Sign In
          </Link>
        </div>
      </header>

      <main className="flex-1 max-w-[760px] w-full mx-auto px-4 sm:px-6 py-8 sm:py-12 space-y-6">
        <div className="space-y-2">
          <p className="text-xs font-semibold text-brand uppercase tracking-wider">
            Last updated: {lastUpdated}
          </p>
          <h1 className="text-2xl sm:text-3xl font-semibold text-fg tracking-tight">
            {title}
          </h1>
          <p className="text-sm text-fg-muted leading-relaxed">{subtitle}</p>
        </div>

        <div className="rounded-[20px] bg-surface border border-line divide-y divide-line">
          {sections.map((section, idx) => (
            <section key={section.title} className="p-5 sm:p-7 space-y-2.5">
              <h2 className="text-base font-semibold text-fg tracking-tight">
                {idx + 1}. {section.title}
              </h2>
              <p className="text-sm text-fg-muted leading-relaxed">
                {section.body}
              </p>
              {section.bullets && section.bullets.length > 0 && (
                <ul className="list-disc pl-5 space-y-1.5 text-sm text-fg-muted leading-relaxed pt-1">
                  {section.bullets.map((bullet) => (
                    <li key={bullet}>{bullet}</li>
                  ))}
                </ul>
              )}
            </section>
          ))}
        </div>
      </main>

      <footer className="border-t border-line bg-surface">
        <div className="max-w-[760px] w-full mx-auto px-4 sm:px-6 py-5 flex flex-wrap items-center justify-between gap-3 text-xs text-fg-muted">
          <Link
            href="/"
            className="inline-flex items-center gap-1.5 font-semibold text-fg hover:text-brand transition-colors min-h-[36px]"
          >
            <ArrowLeft className="w-3.5 h-3.5" />
            <span>Back to UniCampus</span>
          </Link>
          <div className="flex items-center gap-4">
            <Link
              href={activeDoc === "privacy" ? "/terms" : "/privacy"}
              className="hover:text-fg transition-colors font-medium"
            >
              {activeDoc === "privacy" ? "Terms of Service" : "Privacy Policy"}
            </Link>
            <a
              href="mailto:abubakkarsakib360@gmail.com"
              className="hover:text-fg transition-colors font-medium"
            >
              abubakkarsakib360@gmail.com
            </a>
          </div>
        </div>
      </footer>
    </div>
  );
}
