/** Keeps generated palettes readable: the app puts white text on panels and black icons on the accent. */

const channels = (hex: string) => [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16));

export function luminance(hex: string): number {
  const [r, g, b] = channels(hex).map((c) => {
    const v = c / 255;
    return v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

export function contrast(a: string, b: string): number {
  const [low, high] = [luminance(a), luminance(b)].sort((x, y) => x - y);
  return (high + 0.05) / (low + 0.05);
}

const mix = (hex: string, towards: number, by: number) =>
  "#" + channels(hex).map((c) => Math.round(c + (towards - c) * by).toString(16).padStart(2, "0")).join("");

/** Moves a colour towards black or white, a little at a time, until it stands out enough from `against`. */
function until(hex: string, against: string, ratio: number, towards: 0 | 255): string {
  let colour = hex;
  for (let by = 0.05; contrast(colour, against) < ratio && by <= 1; by += 0.05) colour = mix(hex, towards, by);
  return colour;
}

export const darkEnough = (hex: string) => until(hex, "#ffffff", 7, 0);
export const lightEnough = (hex: string) => until(hex, "#000000", 11, 255);

/** The title sits on the upper sky, so it is white unless the sky is too light for it. */
export function inkFor(sky: string[], ridge: string): string {
  const worst = (ink: string) => Math.min(contrast(ink, sky[0]), contrast(ink, sky[1]));
  const dark = until(ridge, sky[0], 7, 0);
  return worst("#ffffff") >= 3 || worst("#ffffff") >= worst(dark) ? "#ffffff" : dark;
}
