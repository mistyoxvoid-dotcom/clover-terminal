/**
 * MODIFIED by Clover Terminal: the mark over a live chart, bottom left of its
 * price pane, where the engine leaves it to the page (`set_page_mark`). It is
 * Clover's own mark (mark.svg), still: the owl that used to perch here and fly
 * off was Tradoor's logo, and this build carries none of it. A picture of the
 * chart gets the same mark stamped in that corner (lib/capture-title).
 */
export function ChartMark(props: { x: number; y: number; paused: boolean }) {
  return (
    <span class="chart-mark" style={{ left: `${props.x}px`, top: `${props.y}px` }}>
      <img class="perch" src="/mark.svg" alt="" draggable={false} />
    </span>
  );
}
