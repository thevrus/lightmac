/**
  Home titles come in two beats; the hero and the features title put the second on its own line.
  A title may mark the turn with " | "; without a mark it turns after its first sentence or clause.
*/
export function splitTitle(text: string): [string, string] {
  const mark = text.indexOf(" | ");
  if (mark >= 0) return [text.slice(0, mark + 1), text.slice(mark + 3)];
  const turn =
    /^(.+?(?:[.?!](?=\s)|[。？！、，]))(\s*)(\S.*)$/u.exec(text) ?? /^(.+?,)(\s+)(\S.*)$/u.exec(text);
  return turn ? [turn[1] + turn[2], turn[3]] : [text, ""];
}

export const plainTitle = (text: string) => text.replace(" | ", " ");
