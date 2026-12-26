"use client";

import { useState, useSyncExternalStore } from "react";
import { motion } from "motion/react";
import { ClipboardPaste, Layers, Plus, X } from "lucide-react";
import { KindTile } from "./hero/parts";
import type { Kind } from "./hero/model";

/* ---------------------------------------------------------------------- */
/* Snippets: fill one in, as the app asks for it                           */
/* ---------------------------------------------------------------------- */

const never = () => () => {};

/** Today, written as the app writes {{date}}. The server does not know it. */
function useToday() {
  return useSyncExternalStore(
    never,
    () =>
      new Date().toLocaleDateString("en-GB", {
        day: "numeric",
        month: "long",
        year: "numeric",
      }),
    () => "today’s date",
  );
}

/** A blank in the text: its name until it is filled in. */
function Blank({ name, value }: { name: string; value: string }) {
  return value ? (
    <span className="rounded-md bg-white/[0.16] px-1 font-medium text-white">
      {value}
    </span>
  ) : (
    <span className="font-mono text-[0.9em] text-white/50">{`{{${name}}}`}</span>
  );
}

export function SnippetDemo() {
  const [name, setName] = useState("");
  const [order, setOrder] = useState("");
  const today = useToday();

  return (
    <div className="rounded-2xl border border-white/[0.14] bg-[rgb(20_20_26/0.6)] p-4 shadow-[inset_0_1px_0_rgb(255_255_255/0.3)]">
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        {[
          { label: "Name", value: name, set: setName, max: 30 },
          { label: "Order number", value: order, set: setOrder, max: 16 },
        ].map((field) => (
          <label key={field.label} className="block text-[0.78rem] font-semibold text-white/70">
            {field.label}
            <input
              type="text"
              autoComplete="off"
              maxLength={field.max}
              value={field.value}
              onChange={(event) => field.set(event.target.value)}
              placeholder={field.label}
              className="mt-1.5 h-10 w-full rounded-xl bg-white/[0.09] px-3.5 text-[0.92rem] font-normal text-white outline-none transition-colors duration-200 placeholder:text-white/50 hover:bg-white/[0.12] focus:bg-white/[0.16]"
            />
          </label>
        ))}
      </div>
      <p className="mb-1.5 mt-4 text-[0.78rem] font-semibold text-white/70">
        Preview
      </p>
      <p className="min-h-[92px] break-words rounded-xl bg-white/[0.07] px-3.5 py-3 text-[0.92rem] leading-relaxed text-white/85">
        Hi <Blank name="Name" value={name.trim()} />,
        <br />
        thank you for order <Blank name="Order number" value={order.trim()} />{" "}
        of <Blank name="date" value={today} />.
      </p>
    </div>
  );
}

/* ---------------------------------------------------------------------- */
/* The shelf: put things on it, take them off                              */
/* ---------------------------------------------------------------------- */

const THINGS: { id: string; kind: Kind; title: string }[] = [
  { id: "pdf", kind: "file", title: "summary.pdf" },
  { id: "photo", kind: "image", title: "holiday.png" },
  { id: "note", kind: "text", title: "Room 4B, 3 pm" },
];

export function ShelfDemo() {
  const [shelf, setShelf] = useState<string[]>(["photo"]);

  const thing = (id: string) => THINGS.find((item) => item.id === id)!;
  const loose = THINGS.filter((item) => !shelf.includes(item.id));

  const chip = (id: string, onShelf: boolean) => {
    const item = thing(id);
    return (
      <motion.button
        key={id}
        layoutId={`shelf-${id}`}
        type="button"
        aria-label={
          onShelf
            ? `Take ${item.title} off the shelf`
            : `Put ${item.title} on the shelf`
        }
        onClick={() =>
          setShelf((now) =>
            onShelf ? now.filter((other) => other !== id) : [...now, id],
          )
        }
        transition={{ type: "spring", stiffness: 420, damping: 34 }}
        className="flex h-10 max-w-full items-center gap-2 rounded-xl bg-white/[0.12] pl-1.5 pr-2.5 text-[0.82rem] font-medium transition-colors duration-150 hover:bg-white/[0.2]"
      >
        <KindTile kind={item.kind} size={26} />
        <span className="truncate">{item.title}</span>
        {onShelf ? (
          <X size={13} className="shrink-0 text-white/60" />
        ) : (
          <Plus size={13} className="shrink-0 text-white/60" />
        )}
      </motion.button>
    );
  };

  return (
    <div className="overflow-hidden rounded-2xl border border-white/[0.14] bg-[linear-gradient(150deg,#2b2b2b,#0d0d0d_62%,#000)] p-3">
      <div
        role="group"
        aria-label="On the shelf"
        className="rounded-xl border border-white/[0.16] bg-[rgb(20_20_26/0.55)] p-3 shadow-[inset_0_1px_0_rgb(255_255_255/0.4)]"
      >
        <p className="mb-2.5 flex items-center gap-2 text-[0.78rem] font-semibold text-white/80">
          <Layers size={14} /> Shelf
          <span
            aria-live="polite"
            className="rounded-full bg-white px-1.5 text-[0.68rem] leading-[1.15rem] text-black"
          >
            {shelf.length}
          </span>
        </p>
        <div className="flex min-h-[90px] flex-wrap content-start gap-2">
          {shelf.map((id) => chip(id, true))}
          {shelf.length === 0 && (
            <p className="w-full self-center text-center text-[0.85rem] text-dim">
              Nothing on the shelf.
            </p>
          )}
        </div>
      </div>
      <div
        role="group"
        aria-label="On the desktop"
        className="flex min-h-[106px] flex-wrap content-start gap-2 px-3 pt-4"
      >
        {loose.map((item) => chip(item.id, false))}
        {loose.length === 0 && (
          <p className="flex w-full items-center justify-center gap-2 text-[0.85rem] text-dim">
            <ClipboardPaste size={15} /> All of it is on the shelf.
          </p>
        )}
      </div>
    </div>
  );
}
