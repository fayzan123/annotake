// The picture beside "Show only what matters": the overlay an area is dragged on, as the app draws it. A desktop of
// 720 × 450 units with Acme open, dimmed but for the area, with the size of the frames under the area's corner and the
// app's hint where the pill goes. It's a still, built once and hidden from screen readers; the text beside it is real.
import { element, place, setAcme, stateAfter } from './acme.js';
import { menubar, windowAt } from './steps.js';

/** Where Acme sits on the desktop, and how many times its own size. */
const WINDOW = { at: [154, 96], scale: 2.1 };

/**
 * The area, in the desktop's units: around Acme's main pane. The desktop stands for a 1512-point Retina screen, so the
 * area is 600 × 361 points, and its frames are 1200 × 722 px.
 */
export const AREA = { at: [272, 134], size: [286, 172], label: '1200 × 722' };

/** The app's own words (AreaChooserView.hint). */
export const HINT = 'Drag the area to record · Esc cancels';

/** How far the label sits under the area. */
const LABEL_GAP = 8;

export function initAreaShot(shot) {
  menubar(shot);
  setAcme(windowAt(shot, WINDOW.at, WINDOW.scale), stateAfter(1));
  // The area's shadow is the dim, so the area itself stays clear.
  const area = element('div', 'area');
  place(area, AREA.at);
  area.style.width = `${AREA.size[0]}em`;
  area.style.height = `${AREA.size[1]}em`;
  // Placed in the desktop's units; its text sets its own size inside.
  const label = element('div', 'area-label');
  label.append(element('span', '', AREA.label));
  place(label, [AREA.at[0], AREA.at[1] + AREA.size[1] + LABEL_GAP]);
  const pointer = element('div', 'crosshair');
  place(pointer, [AREA.at[0] + AREA.size[0], AREA.at[1] + AREA.size[1]]);
  shot.append(area, label, element('div', 'hint', HINT), pointer);
}
