import { describe, expect, it } from 'vitest';
import {
  parseInlineBold,
  parseReplyBlocks,
  SHOWCASE_QUICK_PROMPTS,
} from './testChatFormat';

describe('testChatFormat', () => {
  it('splits **bold** spans safely without emitting HTML', () => {
    const spans = parseInlineBold('মোট: **৳১,২৮৫** (ঢাকার বাইরে)');
    expect(spans).toEqual([
      { text: 'মোট: ', bold: false },
      { text: '৳১,২৮৫', bold: true },
      { text: ' (ঢাকার বাইরে)', bold: false },
    ]);
  });

  it('preserves raw HTML tags as plain literal text (XSS-safe)', () => {
    const payload = '<script>alert(1)</script> **safe**';
    const blocks = parseReplyBlocks(payload);
    expect(blocks).toEqual([
      {
        type: 'paragraph',
        spans: [
          { text: '<script>alert(1)</script> ', bold: false },
          { text: 'safe', bold: true },
        ],
      },
    ]);
  });

  it('groups bullet lines into list blocks and keeps spacers between paragraphs', () => {
    const blocks = parseReplyBlocks(
      'হিসাব:\n- Hawa scarf — **৳৬২০**\n- Rong tee — **৳৫৪০**\n\nমোট **৳১,১৬০**'
    );
    expect(blocks.map(b => b.type)).toEqual([
      'paragraph',
      'list',
      'spacer',
      'paragraph',
    ]);
    expect(blocks[1].items).toHaveLength(2);
    expect(blocks[1].items[0]).toEqual([
      { text: 'Hawa scarf — ', bold: false },
      { text: '৳৬২০', bold: true },
    ]);
  });

  it('returns empty array for blank or null replies', () => {
    expect(parseReplyBlocks('')).toEqual([]);
    expect(parseReplyBlocks('   \n  ')).toEqual([]);
    expect(parseReplyBlocks(null)).toEqual([]);
  });

  it('splits intro lines ending in a colon before bullet items', () => {
    const blocks = parseReplyBlocks(
      'হিসাবটা এভাবে দাঁড়াচ্ছে:- Hawa scarf × ২\n- Rong tee × ১'
    );
    expect(blocks.map(b => b.type)).toEqual(['paragraph', 'list']);
    expect(blocks[0].spans).toEqual([
      { text: 'হিসাবটা এভাবে দাঁড়াচ্ছে:', bold: false },
    ]);
    expect(blocks[1].items).toHaveLength(2);
    expect(blocks[1].items[0]).toEqual([
      { text: 'Hawa scarf × ২', bold: false },
    ]);
  });

  it('exposes four bilingual quick-prompt chips for live demos', () => {
    expect(SHOWCASE_QUICK_PROMPTS).toHaveLength(4);
    for (const prompt of SHOWCASE_QUICK_PROMPTS) {
      expect(prompt.id).toBeTruthy();
      expect(prompt.labelEn).toBeTruthy();
      expect(prompt.labelBn).toBeTruthy();
      expect(prompt.text).toBeTruthy();
    }
  });
});
