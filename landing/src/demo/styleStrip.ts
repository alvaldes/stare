// StareCore's ToolStyleStrip: what the strip beside the bar offers for the
// armed tool, which choice is armed, and the order a second press of the
// tool's key cycles through.
import { type MarkStyle, REDACTION_STYLES, type ToolId } from './model'

export interface StyleChoice {
  /** The strip's short label. */
  label: string
  /** The tooltip: the full name where the label shortens it. */
  help: string
  /** What arming it sets; the other styles stay as they are. */
  patch: Partial<MarkStyle>
}

const plain = (label: string, patch: Partial<MarkStyle>): StyleChoice => ({ label, help: label, patch })

const REDACTION_CHOICES: StyleChoice[] = REDACTION_STYLES.map((r) => ({ label: r.label, help: r.title, patch: { redaction: r.id } }))
const HEAD_CHOICES = [plain('Open head', { arrowHead: 'open' }), plain('Filled head', { arrowHead: 'filled' })]
const FILL_CHOICES = [plain('Outline', { filled: false }), plain('Filled', { filled: true })]

/** The tool's choices in the strip's order; empty for a tool without a style. */
export function styleChoices(tool: ToolId): StyleChoice[] {
  switch (tool) {
    case 'blur':
      return REDACTION_CHOICES
    case 'arrow':
      return HEAD_CHOICES
    case 'rectangle':
    case 'ellipse':
      return FILL_CHOICES
    default:
      return []
  }
}

const matches = (choice: StyleChoice, style: MarkStyle) =>
  Object.entries(choice.patch).every(([key, value]) => style[key as keyof MarkStyle] === value)

/** The armed choice for `tool`, or null for a tool without a style. */
export function chosenChoice(tool: ToolId, style: MarkStyle): StyleChoice | null {
  return styleChoices(tool).find((choice) => matches(choice, style)) ?? null
}

/** `style` with `choice` armed. */
export function applyChoice(choice: StyleChoice, style: MarkStyle): MarkStyle {
  return { ...style, ...choice.patch }
}

/** `style` with `tool`'s next choice armed, wrapping after the last. */
export function cycleStyle(tool: ToolId, style: MarkStyle): MarkStyle {
  const choices = styleChoices(tool)
  const current = chosenChoice(tool, style)
  if (!current) return style
  return applyChoice(choices[(choices.indexOf(current) + 1) % choices.length], style)
}

/** A tool's key: arms the tool, or cycles its style when it is already armed. */
export function pressTool(current: ToolId, pressed: ToolId, style: MarkStyle): { tool: ToolId; style: MarkStyle } {
  if (pressed !== current) return { tool: pressed, style }
  return { tool: current, style: cycleStyle(current, style) }
}
