import { describe, expect, it } from 'vitest';
import { mount } from '@vue/test-utils';
import TestChatTracePanel from './TestChatTracePanel.vue';

describe('TestChatTracePanel', () => {
  it('shows empty guidance when no turn has been sent yet', () => {
    const wrapper = mount(TestChatTracePanel, {
      props: { turn: null, locale: 'en' },
    });
    expect(wrapper.attributes('data-testid')).toBe('live-trace-panel');
    expect(wrapper.text()).toContain('Send a message to inspect model rounds');
  });

  it('displays rounds, tool calls, latency, provider, and tool sequence', () => {
    const wrapper = mount(TestChatTracePanel, {
      props: {
        locale: 'en',
        turn: {
          outcome: 'answer',
          publication_version: 15,
          trace: {
            rounds: 2,
            tool_calls: 3,
            duration_ms: 2440,
            provider: 'openai_compatible',
            model: 'deepseek-v4.1-flash:free',
            events: [
              {
                type: 'tool_call',
                round: 0,
                tool: 'search_catalogue',
                status: 'ok',
                duration_ms: 42,
              },
              {
                type: 'tool_call',
                round: 1,
                tool: 'calculate_quote',
                status: 'ok',
                duration_ms: 19,
              },
            ],
          },
        },
      },
    });
    expect(wrapper.text()).toContain('Read-only · Agentic');
    expect(wrapper.text()).toContain('2.44s');
    expect(wrapper.text()).toContain('deepseek-v4.1-flash:free');
    expect(wrapper.text()).toContain('#15');
    expect(wrapper.text()).toContain('search_catalogue');
    expect(wrapper.text()).toContain('calculate_quote');
  });

  it('renders safe fallback pill in Bangla when outcome is safe_fallback', () => {
    const wrapper = mount(TestChatTracePanel, {
      props: {
        locale: 'bn',
        turn: {
          outcome: 'safe_fallback',
          trace: { rounds: 1, tool_calls: 0, duration_ms: 1200, events: [] },
        },
      },
    });
    expect(wrapper.text()).toContain('নিরাপদ বিকল্প উত্তর');
    expect(wrapper.text()).toContain('অফলাইন');
  });

  it('displays token usage row from trace.usage and emits select-turn and ask-next', async () => {
    const wrapper = mount(TestChatTracePanel, {
      props: {
        locale: 'en',
        turnIndex: 1,
        totalTurns: 3,
        turn: {
          outcome: 'answer',
          publication_version: 33,
          trace: {
            rounds: 2,
            tool_calls: 4,
            duration_ms: 3250,
            provider: 'openai_compatible',
            model: 'deepseek-v4.1-flash:free',
            usage: {
              input_tokens: 4200,
              output_tokens: 180,
              cached_input_tokens: 2048,
            },
            events: [],
          },
        },
      },
    });

    expect(wrapper.get('[data-testid="turn-switcher"]').text()).toContain(
      'Turn 2 / 3'
    );
    expect(wrapper.get('[data-testid="trace-tokens-row"]').text()).toBe(
      '4200 in · 180 out · 2048 cached'
    );

    await wrapper.get('[data-testid="trace-prev-turn"]').trigger('click');
    await wrapper.get('[data-testid="trace-next-turn"]').trigger('click');
    await wrapper.get('[data-testid="trace-turn-pill-1"]').trigger('click');
    await wrapper.get('[data-testid="trace-ask-next"]').trigger('click');

    expect(wrapper.emitted('select-turn')).toEqual([[0], [2], [0]]);
    expect(wrapper.emitted('ask-next')).toHaveLength(1);
  });
});
