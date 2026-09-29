// OpenAI chat-completions helper (JSON mode) with a hard timeout.
import { HttpError } from "./http.ts";

export const OPENAI_TIMEOUT_MS = 25_000;

export function openAIKey(): string {
  const key = Deno.env.get("OPENAI_API_KEY");
  if (!key) throw new HttpError(500, "AI not configured");
  return key;
}

export interface ChatOpts {
  model: string;
  temperature: number;
  maxTokens: number;
  /** Tag used in logs only. */
  tag: string;
  /** Per-call timeout; defaults to OPENAI_TIMEOUT_MS. Edge Functions allow ~150 s per request. */
  timeoutMs?: number;
}

export type ChatMsg = { role: "system" | "user" | "assistant"; content: string };

/** Calls OpenAI in JSON mode and returns the parsed top-level object. Throws HttpError(502) on failure. */
export async function chatJSON(
  system: string,
  messages: ChatMsg[],
  opts: ChatOpts,
): Promise<Record<string, unknown>> {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), opts.timeoutMs ?? OPENAI_TIMEOUT_MS);
  let res: Response;
  try {
    res = await fetch("https://api.openai.com/v1/chat/completions", {
      method: "POST",
      signal: ctrl.signal,
      headers: {
        "Authorization": `Bearer ${openAIKey()}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        model: opts.model,
        temperature: opts.temperature,
        max_tokens: opts.maxTokens,
        response_format: { type: "json_object" },
        messages: [{ role: "system", content: system }, ...messages],
      }),
    });
  } catch (e) {
    clearTimeout(timer);
    if (e instanceof HttpError) throw e;
    const aborted = (e as { name?: string })?.name === "AbortError";
    console.error(`OpenAI ${opts.tag}: ${aborted ? "timeout" : "network error"}`);
    throw new HttpError(502, aborted ? "AI request timed out" : "AI request failed");
  }
  try {
    if (!res.ok) {
      const detail = (await res.text().catch(() => "")).slice(0, 200);
      console.error(`OpenAI ${opts.tag} error ${res.status}: ${detail}`);
      throw new HttpError(502, `AI request failed (${res.status})`);
    }
    const data = await res.json();
    const content = data?.choices?.[0]?.message?.content;
    if (typeof content !== "string") throw new HttpError(502, "AI returned no content");
    try {
      const parsed = JSON.parse(content);
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) throw new Error("not an object");
      return parsed as Record<string, unknown>;
    } catch {
      throw new HttpError(502, "AI returned malformed JSON");
    }
  } catch (e) {
    if (e instanceof HttpError) throw e;
    const aborted = (e as { name?: string })?.name === "AbortError";
    console.error(`OpenAI ${opts.tag}: ${aborted ? "timeout" : "read error"}`);
    throw new HttpError(502, aborted ? "AI request timed out" : "AI request failed");
  } finally {
    clearTimeout(timer);
  }
}
