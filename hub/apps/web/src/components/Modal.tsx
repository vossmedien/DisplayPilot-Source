import { useEffect, useRef } from "react";
import type { ReactNode } from "react";

export function Modal({ title, closeLabel, closeDisabled = false, onClose, children }: { title: string; closeLabel: string; closeDisabled?: boolean; onClose: () => void; children: ReactNode }) {
  const dialog = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const element = dialog.current;
    if (!element) return;
    if (!element.open) element.showModal();
    const close = (event: Event) => {
      if (closeDisabled) event.preventDefault();
      else onClose();
    };
    element.addEventListener("cancel", close);
    return () => element.removeEventListener("cancel", close);
  }, [closeDisabled, onClose]);
  return (
    <dialog ref={dialog} className="modal" aria-labelledby="modal-title">
      <div className="modal-heading">
        <h2 id="modal-title">{title}</h2>
        <button type="button" className="icon-button" aria-label={closeLabel} disabled={closeDisabled} onClick={onClose}>×</button>
      </div>
      {children}
    </dialog>
  );
}
