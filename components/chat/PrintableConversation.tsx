'use client';

import { createPortal } from 'react-dom';
import type { ClaimRow, MessageWithChildren, ToolCallRow } from '@/lib/chat/types';
import { MessageContent } from './MessageBubble';

/**
 * The shareable version of a conversation, laid out for paper. Rendered into
 * <body> only while exporting; the `.chat-print` rules in globals.css hide it
 * on screen and hide everything else in print.
 *
 * A reader of the PDF can't click a [cN] chip, so each answer lists the claims
 * it cites and the files behind them. Raw tool calls and token costs are
 * internal and deliberately left out.
 */
export function PrintableConversation({ title, messages }: { title: string; messages: MessageWithChildren[] }) {
  return createPortal(
    <div className="chat-print text-[13px] leading-relaxed">
      <header className="border-b border-[var(--line)] pb-3 mb-5">
        <div className="wordmark">calii</div>
        <h1 className="text-[18px] font-bold mt-2 leading-snug">{title}</h1>
        <div className="text-[11px] text-[var(--muted)] mt-1">
          Investigación · {formatDate(messages[0]?.created_at)} · Exportado {formatDate(new Date().toISOString())}
        </div>
      </header>

      {messages.map((m) => (
        <section key={m.id} className="mb-5">
          {m.role === 'user' ? (
            <div className="chat-print-question bg-[var(--line-2)] border-l-4 border-teal-400 rounded-r-lg px-4 py-2.5 font-medium whitespace-pre-wrap">
              {m.content}
            </div>
          ) : (
            <>
              {m.content && <MessageContent text={m.content} claims={m.claims} onClaimClick={() => {}} />}
              {m.status !== 'done' && (
                <p className="text-[12px] italic text-[var(--muted)]">Esta respuesta no se completó.</p>
              )}
              <Evidence message={m} />
            </>
          )}
        </section>
      ))}
    </div>,
    document.body
  );
}

function Evidence({ message }: { message: MessageWithChildren }) {
  const cited = citedClaims(message);
  if (!cited.length) return null;
  return (
    <div className="mt-3 pt-2 border-t border-[var(--line)] text-[10.5px] text-[var(--muted)]">
      <div className="chat-print-heading font-semibold text-[var(--ink-2)] mb-1">Evidencia citada</div>
      {cited.map((c) => {
        const files = sourceFiles(message.tool_calls.find((tc) => tc.id === c.tool_call_id));
        return (
          <div key={c.id} className="chat-print-row flex gap-2 mb-0.5">
            <span className="font-semibold text-teal-700 w-7 flex-none">{c.claim_ref}</span>
            <span>{c.text}{files && <span className="text-[var(--muted-2)]"> — Fuente: {files}</span>}</span>
          </div>
        );
      })}
    </div>
  );
}

/** A turn stores every claim its tools produced; list only those the answer cites, in order of appearance. */
function citedClaims(m: MessageWithChildren): ClaimRow[] {
  const byRef = new Map(m.claims.map((c) => [c.claim_ref, c]));
  const refs = new Set([...m.content.matchAll(/\[(c\d+)\]/g)].map((match) => match[1]));
  return [...refs].flatMap((ref) => byRef.get(ref) ?? []);
}

function sourceFiles(toolCall: ToolCallRow | undefined): string {
  const provenance = toolCall?.provenance as { source?: { file: string }[] } | null | undefined;
  return [...new Set((provenance?.source ?? []).map((s) => s.file))].join(', ');
}

function formatDate(iso: string | undefined): string {
  return iso ? new Date(iso).toLocaleDateString('es-MX', { day: 'numeric', month: 'long', year: 'numeric' }) : '';
}
