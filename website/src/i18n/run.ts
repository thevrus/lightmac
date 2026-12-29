/** A heading that runs on into its text ends as a sentence does in its language, unless it already has its own mark. */
export const asSentence = (title: string, code: string) =>
  /[.!?。！？]$/.test(title) ? title : `${title}${/^(ja|zh)/.test(code) ? "。" : "."}`;
