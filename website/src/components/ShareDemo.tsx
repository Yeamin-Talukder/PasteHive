"use client";

import { useState } from "react";
import { AnimatePresence, motion } from "motion/react";
import { Check, QrCode } from "lucide-react";
import { KindTile } from "./hero/parts";
import type { Kind } from "./hero/model";

/* ---------------------------------------------------------------------- */
/* Sharing with a phone: tick things on the shelf, see the phone's page    */
/* ---------------------------------------------------------------------- */

const FILES: { id: string; kind: Kind; title: string; size: string }[] = [
  { id: "photo", kind: "image", title: "holiday.png", size: "2.4 MB" },
  { id: "pdf", kind: "file", title: "tickets.pdf", size: "310 KB" },
  { id: "list", kind: "file", title: "packing.txt", size: "1 KB" },
];

export function ShareDemo() {
  const [picked, setPicked] = useState<string[]>(["photo", "pdf"]);
  const shared = FILES.filter((file) => picked.includes(file.id));

  const toggle = (id: string) =>
    setPicked((now) =>
      now.includes(id) ? now.filter((other) => other !== id) : [...now, id],
    );

  return (
    <div className="grid grid-cols-1 items-center gap-5 rounded-2xl border border-white/[0.14] bg-[linear-gradient(150deg,#2b2b2b,#0d0d0d_62%,#000)] p-4 sm:grid-cols-[1fr_auto_auto] sm:p-5">
      <div
        role="group"
        aria-label="Choose what to share"
        className="min-w-0 rounded-xl border border-white/[0.16] bg-[rgb(20_20_26/0.55)] p-2 shadow-[inset_0_1px_0_rgb(255_255_255/0.4)]"
      >
        {FILES.map((file) => {
          const on = picked.includes(file.id);
          return (
            <button
              key={file.id}
              type="button"
              role="checkbox"
              aria-checked={on}
              onClick={() => toggle(file.id)}
              className={`flex h-12 w-full items-center gap-2.5 rounded-lg px-2 text-left text-[0.85rem] font-medium transition-colors duration-150 ${
                on ? "bg-white/[0.14]" : "hover:bg-white/[0.07]"
              }`}
            >
              <span
                className={`flex h-[18px] w-[18px] shrink-0 items-center justify-center rounded-full border ${
                  on
                    ? "border-white bg-white text-black"
                    : "border-white/45 text-transparent"
                }`}
              >
                <Check size={12} strokeWidth={3} />
              </span>
              <KindTile kind={file.kind} size={28} />
              <span className="truncate">{file.title}</span>
            </button>
          );
        })}
      </div>

      <div
        aria-hidden="true"
        className="flex items-center justify-center gap-2 text-[0.75rem] text-dim sm:flex-col"
      >
        <QrCode size={44} strokeWidth={1.4} className="text-white" />
        Scan
      </div>

      <div
        role="group"
        aria-label="In the phone’s browser"
        className="mx-auto h-[272px] w-[196px] rounded-[1.7rem] border border-white/25 bg-black p-3 pt-5"
      >
        <p aria-live="polite" className="mb-3 text-[0.92rem] font-semibold">
          {shared.length === 0
            ? "Nothing chosen yet"
            : `${shared.length} ${shared.length === 1 ? "item" : "items"} for you`}
        </p>
        <ul className="flex flex-col gap-1.5">
          <AnimatePresence initial={false} mode="popLayout">
            {shared.map((file) => (
              <motion.li
                key={file.id}
                layout
                initial={{ opacity: 0, y: 8 }}
                animate={{ opacity: 1, y: 0 }}
                exit={{ opacity: 0 }}
                transition={{ duration: 0.2 }}
                className="flex items-center gap-2 rounded-xl bg-white/[0.1] p-2"
              >
                <KindTile kind={file.kind} size={28} />
                <span className="min-w-0 text-[0.76rem] leading-tight">
                  <span className="block truncate font-medium">
                    {file.title}
                  </span>
                  <span className="text-dim">{file.size}</span>
                </span>
              </motion.li>
            ))}
          </AnimatePresence>
        </ul>
      </div>
    </div>
  );
}
