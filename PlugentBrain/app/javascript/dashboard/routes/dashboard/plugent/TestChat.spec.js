import { flushPromises, shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import TestChat from './TestChat.vue';
import { PREVIEW_MAX_POLLS, PREVIEW_POLL_INTERVAL_MS } from './previewPolling';
import {
  createWorkspaceRecord,
  deleteWorkspaceRecord,
  getWorkspace,
  updateWorkspace,
} from './workspaceApi';

const state = vi.hoisted(() => ({ accountId: null, isAdmin: null }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountId: state.accountId }),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: state.isAdmin }),
}));
vi.mock('./workspaceApi', () => ({
  getWorkspace: vi.fn(),
  updateWorkspace: vi.fn(),
  createWorkspaceRecord: vi.fn(),
  deleteWorkspaceRecord: vi.fn(() => Promise.resolve()),
}));

let wrapper;

function mountTestChat() {
  wrapper = shallowMount(TestChat, {
    global: {
      stubs: {
        TestChatQuote: false,
        'router-link': {
          template: '<a v-bind="$attrs"><slot /></a>',
        },
      },
    },
  });
  return wrapper;
}

beforeEach(() => {
  vi.clearAllMocks();
  state.accountId = ref(1);
  state.isAdmin = ref(true);
  getWorkspace.mockImplementation((_shop, path) => {
    if (path === 'settings') {
      return Promise.resolve({
        data: { data: { revision: 4, assistant_enabled: true } },
      });
    }
    if (path === 'test_chat/usage') {
      return Promise.resolve({
        data: {
          data: {
            date: '2026-12-12',
            model_reserved_micro_bdt: 0,
            model_limit_micro_bdt: 5000000,
            preview_turns_per_minute: 5,
          },
        },
      });
    }
    return Promise.resolve({ data: { data: {} } });
  });
});

afterEach(() => wrapper?.unmount());

it('loads persisted assistant_enabled from backend settings and persists toggles via PATCH', async () => {
  updateWorkspace.mockResolvedValueOnce({
    data: { data: { revision: 5, assistant_enabled: false } },
  });
  const view = mountTestChat();
  await flushPromises();

  const toggle = view.get('[data-testid="assistant-enabled-toggle"]');
  expect(toggle.element.checked).toBe(true);

  await toggle.setValue(false);
  await flushPromises();

  expect(updateWorkspace).toHaveBeenCalledWith(1, 'settings', {
    revision: 4,
    assistant_enabled: false,
  });
  expect(toggle.element.checked).toBe(false);
  expect(deleteWorkspaceRecord).not.toHaveBeenCalled();
});

it('reverts the toggle and displays a safe error when saving settings fails', async () => {
  updateWorkspace.mockRejectedValueOnce(new Error('network'));
  const view = mountTestChat();
  await flushPromises();

  const toggle = view.get('[data-testid="assistant-enabled-toggle"]');
  await toggle.setValue(false);
  await flushPromises();

  expect(toggle.element.checked).toBe(true);
  expect(view.text()).toContain(
    'Could not update the assistant setting. Try again.'
  );
});

it('keeps the new shop settings when a previous shop save finishes late', async () => {
  let finishSave;
  updateWorkspace.mockReturnValueOnce(
    new Promise(resolve => {
      finishSave = resolve;
    })
  );
  const view = mountTestChat();
  await flushPromises();

  const toggle = view.get('[data-testid="assistant-enabled-toggle"]');
  await toggle.setValue(false);
  state.accountId.value = 2;
  await flushPromises();
  finishSave({ data: { data: { revision: 5, assistant_enabled: false } } });
  await flushPromises();

  expect(toggle.element.checked).toBe(true);
  expect(toggle.element.disabled).toBe(false);
});

it.each(['Agentic'])(
  'shows the server-selected %s profile before sending',
  async mode => {
    getWorkspace.mockImplementation((_shop, path) =>
      Promise.resolve({
        data: {
          data: {},
          meta: path === 'settings' ? { preview_mode: mode } : {},
        },
      })
    );
    const view = mountTestChat();
    await flushPromises();
    const badge = view.get('[data-testid="preview-mode"]');
    expect(badge.text()).toContain(mode);
    expect(badge.attributes('title')).toContain('checks published shop data');
    expect(badge.attributes('title')).toContain('previous preview reply');
  }
);

it('distinguishes an incomplete generation from an unavailable provider', async () => {
  createWorkspaceRecord.mockResolvedValueOnce({
    data: {
      data: {
        turn_id: '11111111-1111-1111-1111-111111111111',
        preview_session_id: 'signed-session-token',
        status: 'completed',
        outcome: 'safe_fallback',
        reason_code: 'output_truncated',
        reply_text: 'Please try again.',
        sources: [],
      },
    },
  });
  const view = mountTestChat();
  await flushPromises();
  await view.get('#plugent-preview-text').setValue('Describe the range');
  await view.get('form').trigger('submit');
  await flushPromises();
  expect(view.text()).toContain('The answer was cut short');
});

it.each([
  [null, null],
  ['complete', 'Inputs and AI wording remain unverified'],
  ['partial', 'No final total'],
  ['conditional', 'depends on the delivery area'],
  ['unknown', 'could not be checked'],
])(
  'labels Agentic replies with calculator status %s inside details',
  async (calculation, label) => {
    createWorkspaceRecord.mockResolvedValueOnce({
      data: {
        data: {
          turn_id: '11111111-1111-1111-1111-111111111111',
          preview_session_id: 'signed-session-token',
          status: 'completed',
          outcome: 'answer',
          reason_code: 'agentic_model_text',
          trace: {
            events: calculation
              ? [
                  {
                    type: 'tool_call',
                    tool: 'calculate_quote',
                    status: 'ok',
                    calculation,
                    round: 1,
                    resolved_lines: [
                      { item_id: 72, variant_id: 13, quantity: 4 },
                      { item_id: 'private-text', quantity: 2 },
                    ],
                  },
                ]
              : [],
          },
          reply_text: 'What would you like to explore?',
          sources: [],
        },
      },
    });
    const view = mountTestChat();
    await flushPromises();
    await view.get('#plugent-preview-text').setValue('Hello');
    await view.get('form').trigger('submit');
    await flushPromises();
    expect(view.get('[data-testid="turn-meta-strip"]').text()).toContain(
      'Read-only'
    );
    expect(view.find('[data-testid="turn-details-drawer"]').exists()).toBe(
      false
    );
    await view.get('[data-testid="turn-details-toggle"]').trigger('click');
    await flushPromises();
    expect(view.text()).toContain('Agentic · Read-only');
    expect(view.text()).toContain('Read-only preview');
    if (calculation) {
      expect(view.get('[data-testid="calculator-note"]').text()).toContain(
        label
      );
      expect(view.text()).toContain('Item #72 · Variant #13 · Qty 4');
      expect(view.text()).not.toContain('private-text');
      view.vm.locale = 'bn';
      await flushPromises();
      expect(view.text()).toContain('পণ্য #72 · ভ্যারিয়েন্ট #13 · পরিমাণ 4');
      view.vm.locale = 'en';
      await flushPromises();
    } else {
      expect(view.find('[data-testid="calculator-note"]').exists()).toBe(false);
    }
  }
);

it('renders the agent reply, sources, and owner-only execution trace for completed text turns', async () => {
  const completedTurn = {
    turn_id: '11111111-1111-1111-1111-111111111111',
    preview_session_id: 'signed-session-token',
    status: 'completed',
    outcome: 'answer',
    reason_code: 'agent_answer',
    reply_text: 'Black Cotton Panjabi is ৳1850.',
    sources: [
      {
        id: 12,
        kind: 'catalogue_item',
        label: 'Black Cotton Panjabi',
        revision: 2,
        fields_used: ['name', 'price'],
      },
    ],
    trace: {
      provider: 'groq',
      model: 'openai/gpt-oss-20b',
      rounds: 2,
      tool_calls: 1,
      duration_ms: 410,
      events: [
        {
          type: 'tool_call',
          tool: 'search_catalogue',
          status: 'ok',
          arguments: { query: 'panjabi' },
          result_summary: 'items=1',
          duration_ms: 14,
        },
      ],
    },
  };
  createWorkspaceRecord.mockResolvedValueOnce({
    data: { data: completedTurn },
  });

  const view = mountTestChat();
  await flushPromises();

  await view.get('#plugent-preview-text').setValue('Price of panjabi?');
  await view.get('form').trigger('submit');
  await flushPromises();

  expect(view.text()).toContain('Black Cotton Panjabi is ৳1850.');
  await view.get('[data-testid="turn-details-toggle"]').trigger('click');
  const trace = view.get('[data-testid="execution-trace"]');
  expect(trace.text()).toContain('groq');
  expect(trace.text()).toContain('search_catalogue');
  expect(trace.text()).not.toContain('items=1');
  expect(trace.text()).not.toContain('panjabi');
});

it('shows prompt and cached tokens per round and names every business tool', async () => {
  createWorkspaceRecord.mockResolvedValueOnce({
    data: {
      data: {
        turn_id: '33333333-3333-3333-3333-333333333333',
        preview_session_id: 'signed-session-token',
        status: 'completed',
        outcome: 'answer',
        reason_code: 'agent_answer',
        reply_text: 'Two panjabis to Sylhet come to ৳3820.',
        sources: [],
        trace: {
          provider: 'openai_compatible',
          rounds: 2,
          tool_calls: 2,
          duration_ms: 900,
          usage: {
            input_tokens: 6400,
            output_tokens: 50,
            cached_input_tokens: 2816,
          },
          events: [
            { type: 'model_round', round: 1, input_tokens: 3000 },
            {
              type: 'tool_call',
              tool: 'list_catalogue_overview',
              status: 'ok',
              duration_ms: 9,
            },
            {
              type: 'tool_call',
              tool: 'calculate_quote',
              status: 'ok',
              duration_ms: 12,
            },
            {
              type: 'tool_call',
              tool: 'search_catalogue',
              status: 'ok',
              duration_ms: 20,
              scan_complete: true,
              all_returned: false,
              matches: { exact: 1, keyword: 2, spelling: 0, meaning: 1 },
            },
            {
              type: 'tool_call',
              tool: 'search_shop_knowledge',
              status: 'ok',
              duration_ms: 15,
              matches: { exact: 0, keyword: 0, spelling: 0, meaning: 0 },
            },
            {
              type: 'model_round',
              round: 2,
              input_tokens: 3400,
              cached_input_tokens: 2816,
            },
          ],
        },
      },
    },
  });

  const view = mountTestChat();
  await flushPromises();
  await view.get('#plugent-preview-text').setValue('Total for two to Sylhet?');
  await view.get('form').trigger('submit');
  await flushPromises();

  await view.get('[data-testid="turn-details-toggle"]').trigger('click');
  const trace = view.get('[data-testid="execution-trace"]');
  expect(trace.get('[data-testid="trace-tokens"]').text()).toBe(
    'Prompt tokens 6400 · output 50 · reused from cache 2816'
  );
  const rounds = trace.findAll('[data-testid="trace-rounds"] li');
  expect(rounds.map(round => round.text())).toEqual([
    'Round 1: prompt tokens 3000 · reused from cache not reported',
    'Round 2: prompt tokens 3400 · reused from cache 2816',
  ]);
  expect(trace.text()).toContain('list_catalogue_overview (ok)');
  expect(trace.text()).toContain('calculate_quote (ok)');
  expect(trace.text()).toContain('Scan complete · Some results omitted');
  const matches = () =>
    trace.findAll('[data-testid="trace-matches"]').map(item => item.text());
  expect(matches()).toEqual([
    'Found by: 1 exact SKU · 2 keyword · 1 meaning',
    'Found by: no results',
  ]);

  view.vm.locale = 'bn';
  await flushPromises();
  expect(matches()).toEqual([
    'যেভাবে পাওয়া গেছে: 1টি হুবহু SKU · 2টি শব্দ মিলে · 1টি অর্থ মিলে',
    'যেভাবে পাওয়া গেছে: কিছু পাওয়া যায়নি',
  ]);
  expect(trace.get('[data-testid="trace-tokens"]').text()).toContain(
    'ক্যাশ থেকে পুনর্ব্যবহৃত 2816'
  );
  expect(trace.findAll('[data-testid="trace-rounds"] li')[0].text()).toContain(
    'জানানো হয়নি'
  );
  view.vm.locale = 'en';
});

it.each([null, 19])(
  'renders provider rate limits with optional delay %s',
  async delay => {
    createWorkspaceRecord.mockResolvedValueOnce({
      data: {
        data: {
          turn_id: '22222222-2222-2222-2222-222222222222',
          preview_session_id: 'signed-session-token',
          status: 'completed',
          outcome: 'safe_fallback',
          reason_code: 'provider_quota',
          reply_text: 'Sorry, I cannot confirm that right now.',
          sources: [],
          trace: {
            provider: 'groq',
            model: 'openai/gpt-oss-20b',
            rounds: 1,
            tool_calls: 0,
            duration_ms: 150,
            events: [
              {
                type: 'provider_error',
                http_status: 429,
                retry_after_seconds: delay,
              },
            ],
          },
        },
      },
    });

    const view = mountTestChat();
    await flushPromises();

    await view.get('#plugent-preview-text').setValue('Hello');
    await view.get('form').trigger('submit');
    await flushPromises();

    expect(view.text()).toContain('Sorry, I cannot confirm that right now.');
    expect(view.text()).toContain(
      delay
        ? 'wait of 19 seconds'
        : 'The AI provider reached its request limit.'
    );
    view.vm.locale = 'bn';
    await flushPromises();
    expect(view.text()).toContain(delay ? '19 সেকেন্ড' : 'অনুরোধের সীমা');
    view.vm.locale = 'en';
  }
);

it.each(['channel_disabled', 'environment_disabled'])(
  'keeps the global switch editable but blocks submission for %s',
  async reason => {
    getWorkspace.mockResolvedValueOnce({
      data: {
        data: { revision: 3, assistant_enabled: true },
        meta: { test_chat: { enabled: false, reason } },
      },
    });
    const view = mountTestChat();
    await flushPromises();
    const toggle = view.get('[data-testid="assistant-enabled-toggle"]');
    expect(toggle.element.checked).toBe(true);
    expect(toggle.element.disabled).toBe(false);
    expect(view.get('#plugent-preview-text').element.disabled).toBe(true);
    expect(view.get('[data-testid="preview-policy"]').text()).toContain(
      'Test Chat'
    );
    await view.get('form').trigger('submit');
    expect(createWorkspaceRecord).not.toHaveBeenCalled();
    await view.get('[data-testid="preview-policy"] button').trigger('click');
    await flushPromises();
    expect(view.get('#plugent-preview-text').element.disabled).toBe(false);
    expect(updateWorkspace).not.toHaveBeenCalled();
  }
);

it('refreshes policy after suppression and keeps the global setting unchanged', async () => {
  const view = mountTestChat();
  await flushPromises();
  createWorkspaceRecord.mockResolvedValueOnce({
    data: {
      data: {
        status: 'completed',
        outcome: 'suppressed',
        reason_code: 'assistant_disabled',
      },
    },
  });
  getWorkspace.mockResolvedValueOnce({
    data: {
      data: { revision: 5, assistant_enabled: true },
      meta: { test_chat: { enabled: false, reason: 'channel_disabled' } },
    },
  });
  await view.get('#plugent-preview-text').setValue('Hello');
  await view.get('form').trigger('submit');
  await flushPromises();
  expect(view.get('#plugent-preview-text').element.disabled).toBe(true);
  expect(
    view.get('[data-testid="assistant-enabled-toggle"]').element.checked
  ).toBe(true);
  expect(view.text()).toContain('Test Chat is disabled for this shop.');
});

it('clears prior replies when the owner loses access', async () => {
  const view = mountTestChat();
  await flushPromises();
  createWorkspaceRecord
    .mockResolvedValueOnce({
      data: {
        data: {
          status: 'completed',
          outcome: 'answer',
          reply_text: 'Previous reply',
        },
      },
    })
    .mockRejectedValueOnce({ response: { status: 403 } });
  async function submit(message) {
    await view.get('#plugent-preview-text').setValue(message);
    await view.get('form').trigger('submit');
    await flushPromises();
  }
  await submit('First');
  expect(view.text()).toContain('Previous reply');
  await submit('Second');
  expect(view.text()).not.toContain('Previous reply');
  expect(view.get('#plugent-preview-text').element.disabled).toBe(true);
  expect(view.text()).toContain('Only the shop owner can use Test Chat.');
});

it('reloads the current global switch on a stale revision and allows a new save', async () => {
  const view = mountTestChat();
  await flushPromises();
  const toggle = view.get('[data-testid="assistant-enabled-toggle"]');
  updateWorkspace.mockRejectedValueOnce({ response: { status: 409 } });
  getWorkspace.mockResolvedValueOnce({
    data: {
      data: { revision: 6, assistant_enabled: false },
      meta: { test_chat: { enabled: false, reason: 'global_disabled' } },
    },
  });
  await toggle.setValue(false);
  await flushPromises();
  expect(view.get('#plugent-preview-text').element.disabled).toBe(true);
  expect(view.text()).toContain('shop assistant is off');
  updateWorkspace.mockResolvedValueOnce({
    data: {
      data: { revision: 7, assistant_enabled: true },
      meta: { test_chat: { enabled: true, reason: null } },
    },
  });
  await toggle.setValue(true);
  await flushPromises();
  expect(updateWorkspace).toHaveBeenLastCalledWith(1, 'settings', {
    revision: 6,
    assistant_enabled: true,
  });
  expect(view.get('#plugent-preview-text').element.disabled).toBe(false);
});

async function submitPreview(view, message = 'Price?') {
  await view.get('#plugent-preview-text').setValue(message);
  await view.get('form').trigger('submit');
  await flushPromises();
}

const completed = {
  data: {
    data: {
      status: 'completed',
      reply_text: 'Current answer',
      preview_session_id: 'session',
    },
  },
};

function quoteResponse() {
  return {
    data: {
      data: {
        ...completed.data.data,
        turn_id: 'quote-turn',
        outcome: 'answer',
        publication_version: 9,
        quote_preview: {
          state: 'ready',
          lines: [
            {
              name: 'Loom',
              sku: 'AA-93',
              quantity: 2,
              unit_price_bdt: '80.00',
              subtotal_bdt: '160.00',
            },
          ],
          subtotal_bdt: '160.00',
          delivery_fee_bdt: '60.00',
          total_bdt: '220.00',
          expires_at: Math.floor(Date.now() / 1000) + 60,
        },
      },
    },
  };
}

it('simulates a quote only after rechecking the same turn', async () => {
  const response = quoteResponse();
  createWorkspaceRecord.mockResolvedValueOnce(response);
  const view = mountTestChat();
  await flushPromises();
  await submitPreview(view);
  const card = view.get('[data-testid="quote-preview"]');
  expect(card.text()).toContain('৳220.00');
  expect(view.get('[data-testid="turn-meta-strip"]').text()).toContain('Pub #9');
  await view.get('[data-testid="turn-details-toggle"]').trigger('click');
  expect(view.text()).toContain('publication 9');
  getWorkspace.mockResolvedValueOnce(response);
  await card.get('button[type="button"]').trigger('click');
  await flushPromises();
  expect(getWorkspace).toHaveBeenCalledWith(
    1,
    'test_chat/turns/quote-turn',
    expect.any(Object)
  );
  expect(card.text()).toContain('No order was placed');
  expect(createWorkspaceRecord).toHaveBeenCalledTimes(1);
  view.vm.locale = 'bn';
  await flushPromises();
  expect(card.text()).toContain('কোনো অর্ডার হয়নি');
  view.vm.locale = 'en';
});

it('expires the preview without triggering a confirmation or sending again', async () => {
  vi.useFakeTimers();
  try {
    createWorkspaceRecord.mockResolvedValueOnce(quoteResponse());
    const view = mountTestChat();
    await flushPromises();
    await submitPreview(view);
    const card = view.get('[data-testid="quote-preview"]');
    expect(card.get('button').attributes('type')).toBe('button');
    await vi.advanceTimersByTimeAsync(61000);
    expect(card.text()).toContain('Quote expired');
    expect(card.find('button').exists()).toBe(false);
    expect(createWorkspaceRecord).toHaveBeenCalledTimes(1);
  } finally {
    vi.useRealTimers();
  }
});

it('blocks a suppressed recheck and hides the old amount', async () => {
  createWorkspaceRecord.mockResolvedValueOnce(quoteResponse());
  const view = mountTestChat();
  await flushPromises();
  await submitPreview(view);
  getWorkspace.mockResolvedValueOnce({
    data: { data: { outcome: 'suppressed' } },
  });
  const card = view.get('[data-testid="quote-preview"]');
  await card.get('button').trigger('click');
  await flushPromises();
  expect(card.text()).toContain('no longer be verified');
  expect(card.text()).not.toContain('220.00');
  expect(view.text()).not.toContain('Current answer');
  expect(card.find('button').exists()).toBe(false);
});

it('explains incomplete usage without rendering raw events', async () => {
  createWorkspaceRecord.mockResolvedValueOnce({
    data: {
      data: {
        ...completed.data.data,
        reason_code: 'agentic_model_text',
        trace: {
          attempts: 2,
          usage: { input_tokens: 520, thinking_tokens: 23 },
          prompt_bytes: 2400,
          used_context: true,
          unresolved_count: 1,
          usage_incomplete: true,
          events: [
            { type: 'tool_call', tool: 'search_catalogue', status: 'ok' },
            { type: 'output_rejected', reason: 'private text' },
            { type: 'output_rejected', reason: 'oversized' },
            { type: 'output_rejected', reason: 'final_tool_request' },
            { type: 'provider_error', http_status: 429, error: 'private text' },
          ],
        },
      },
    },
  });
  const view = mountTestChat();
  await flushPromises();
  await submitPreview(view);
  await view.get('[data-testid="turn-details-toggle"]').trigger('click');
  const panel = view.get('[data-testid="execution-trace"]');
  expect(panel.classes()).toContain('[overflow-wrap:anywhere]');
  expect(panel.text()).toContain('Provider attempts 2');
  expect(panel.text()).toContain('Reasoning tokens 23');
  expect(panel.text()).toContain('preview character limit');
  expect(panel.text()).toContain('another lookup in the final round');
  expect(panel.text()).toContain('output not reported');
  expect(panel.text()).toContain('Prompt messages 2400 bytes');
  expect(panel.text()).toContain('Catalogue searched');
  expect(panel.text()).toContain('Accepted conversation context');
  expect(panel.text()).toContain('remain unconfirmed');
  expect(panel.text()).toContain('flagged for review: 1');
  expect(panel.text()).toContain('counts are incomplete');
  expect(panel.text()).toContain('rejected an AI draft');
  expect(panel.text()).toContain('usage limit');
  expect(panel.text()).not.toContain('private text');
  view.vm.locale = 'bn';
  await flushPromises();
  expect(panel.text()).toContain('এখনও নিশ্চিত');
  expect(panel.text()).toContain('সব টোকেনের হিসাব');
  view.vm.locale = 'en';
});

it('checks the original ID after a lost POST response and blocks duplicate submits', async () => {
  createWorkspaceRecord.mockRejectedValueOnce(new Error('offline'));
  const view = mountTestChat();
  await flushPromises();
  await submitPreview(view);
  const id = createWorkspaceRecord.mock.calls[0][2].request_id;
  await view.get('form').trigger('submit');
  getWorkspace.mockResolvedValueOnce(completed);
  await view.get('[data-testid="resume-preview"]').trigger('click');
  await flushPromises();
  expect(createWorkspaceRecord).toHaveBeenCalledTimes(1);
  expect(getWorkspace).toHaveBeenCalledWith(
    1,
    `test_chat/turns/${id}`,
    expect.any(Object)
  );
  expect(view.text()).toContain('Current answer');
});

it('pauses when the polling budget runs out and resumes with a read', async () => {
  const view = mountTestChat();
  await flushPromises();
  vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
  try {
    const running = { data: { data: { status: 'running', turn_id: 'turn' } } };
    createWorkspaceRecord.mockResolvedValueOnce(running);
    const defaultGet = getWorkspace.getMockImplementation();
    getWorkspace.mockImplementation((shop, path) =>
      path.endsWith('/turn') ? Promise.resolve(running) : defaultGet(shop, path)
    );
    await submitPreview(view);
    await vi.advanceTimersByTimeAsync(
      PREVIEW_MAX_POLLS * PREVIEW_POLL_INTERVAL_MS
    );
    expect(view.get('#plugent-preview-text').element.disabled).toBe(true);
    expect(view.text()).toContain('Still waiting for a result');
    await view.get('form').trigger('submit');
    getWorkspace.mockResolvedValueOnce(completed);
    await view.get('[data-testid="resume-preview"]').trigger('click');
    await flushPromises();
    expect(view.text()).toContain('Current answer');
    expect(createWorkspaceRecord).toHaveBeenCalledTimes(1);
  } finally {
    vi.useRealTimers();
  }
});

it('cancels a pending request and ignores the late answer', async () => {
  let finish;
  createWorkspaceRecord.mockReturnValueOnce(
    new Promise(resolve => {
      finish = resolve;
    })
  );
  const view = mountTestChat();
  await flushPromises();
  await submitPreview(view);
  await view.get('form').trigger('submit');
  expect(createWorkspaceRecord).toHaveBeenCalledTimes(1);
  await view.get('[data-testid="cancel-preview"]').trigger('click');
  await flushPromises();
  finish(completed);
  await flushPromises();
  expect(view.text()).not.toContain('Current answer');
  expect(view.text()).toContain('Request cancelled');
  expect(deleteWorkspaceRecord).toHaveBeenCalledTimes(1);
  expect(view.get('#plugent-preview-text').element.disabled).toBe(false);
});

it('drops paused requests when switching shops or losing owner access', async () => {
  createWorkspaceRecord.mockRejectedValueOnce(new Error('offline'));
  const view = mountTestChat();
  await flushPromises();
  await submitPreview(view);
  state.accountId.value = 2;
  await flushPromises();
  expect(deleteWorkspaceRecord.mock.calls[0][0]).toBe(1);
  expect(view.find('[data-testid="resume-preview"]').exists()).toBe(false);
  expect(view.get('#plugent-preview-text').element.value).toBe('');
  state.isAdmin.value = false;
  await flushPromises();
  expect(view.find('form').exists()).toBe(false);
});

it('releases a failed turn and uses a fresh ID only on explicit submission', async () => {
  createWorkspaceRecord
    .mockResolvedValueOnce({ data: { data: { status: 'failed' } } })
    .mockResolvedValueOnce(completed);
  const view = mountTestChat();
  await flushPromises();
  await submitPreview(view);
  expect(view.get('[role="alert"]').text()).toContain('failed');
  await submitPreview(view);
  const ids = createWorkspaceRecord.mock.calls.map(call => call[2].request_id);
  expect(new Set(ids).size).toBe(2);
});

it('retains the request after a failed cancel and releases it on expiry', async () => {
  createWorkspaceRecord.mockRejectedValueOnce(new Error('offline'));
  deleteWorkspaceRecord.mockRejectedValueOnce(new Error('network'));
  const view = mountTestChat();
  await flushPromises();
  await submitPreview(view);
  await view.get('[data-testid="cancel-preview"]').trigger('click');
  await flushPromises();
  expect(view.text()).toContain('Cancellation could not be confirmed');
  getWorkspace.mockRejectedValueOnce({ response: { status: 404 } });
  await view.get('[data-testid="resume-preview"]').trigger('click');
  await flushPromises();
  expect(view.text()).toContain('unavailable or expired');
  expect(view.find('[data-testid="cancel-preview"]').exists()).toBe(false);
  expect(createWorkspaceRecord).toHaveBeenCalledTimes(1);
});

it('stays text-only even with older usage fields', async () => {
  getWorkspace.mockResolvedValue({
    data: {
      data: { revision: 4, assistant_enabled: true, photo_enabled: true },
    },
  });
  const view = mountTestChat();
  await flushPromises();
  expect(view.find('input[type="file"]').exists()).toBe(false);
  expect(view.get('form').exists()).toBe(true);
});

it.each([
  ['TestChatHandoff', 'handoff', { handoff: { reason: 'payment_proof' } }],
])(
  'presents recovered %s only in the original shop',
  async (component, prop, fields) => {
    createWorkspaceRecord.mockRejectedValueOnce(new Error('offline'));
    const view = mountTestChat();
    await flushPromises();
    await submitPreview(view);
    getWorkspace.mockResolvedValueOnce({
      data: { data: { status: 'completed', ...fields } },
    });
    await view.get('[data-testid="resume-preview"]').trigger('click');
    await flushPromises();
    expect(view.getComponent({ name: component }).props(prop)).toEqual(
      fields.cards?.[0] || fields.handoff
    );
    state.accountId.value = 2;
    await flushPromises();
    expect(view.findComponent({ name: component }).exists()).toBe(false);
  }
);

it('guards duplicate submits inside one tab but does not coordinate a second mounted tab', async () => {
  let finishTabOne;
  createWorkspaceRecord
    .mockReturnValueOnce(
      new Promise(resolve => {
        finishTabOne = resolve;
      })
    )
    .mockResolvedValueOnce(completed);

  const tabOne = mountTestChat();
  const tabTwo = shallowMount(TestChat, {
    global: {
      stubs: {
        'router-link': {
          template: '<a v-bind="$attrs"><slot /></a>',
        },
      },
    },
  });
  try {
    await flushPromises();

    await tabOne.get('#plugent-preview-text').setValue('SYN-101 er dam koto?');
    await tabOne.get('form').trigger('submit');
    await tabOne.get('form').trigger('submit');
    expect(createWorkspaceRecord).toHaveBeenCalledTimes(1);

    await tabTwo.get('#plugent-preview-text').setValue('কাপড় কী?');
    await tabTwo.get('form').trigger('submit');
    await flushPromises();

    expect(createWorkspaceRecord).toHaveBeenCalledTimes(2);
    const [firstPayload, secondPayload] = createWorkspaceRecord.mock.calls.map(
      call => call[2]
    );
    expect(firstPayload.request_id).not.toBe(secondPayload.request_id);
    expect(firstPayload.preview_session_id).toBeNull();
    expect(secondPayload.preview_session_id).toBeNull();

    finishTabOne(completed);
    await flushPromises();
  } finally {
    tabTwo.unmount();
  }
});

it('shows a busy alert and preserves the unsent draft text on 409 preview_turn_busy', async () => {
  createWorkspaceRecord.mockRejectedValueOnce({
    response: { status: 409, data: { error: { code: 'preview_turn_busy' } } },
  });
  const view = mountTestChat();
  await flushPromises();
  await submitPreview(view, 'Unsent follow-up draft');
  expect(view.get('[role="alert"]').text()).toContain(
    'Another test message is already running'
  );
  expect(view.get('#plugent-preview-text').element.value).toBe(
    'Unsent follow-up draft'
  );
  expect(view.get('#plugent-preview-text').element.disabled).toBe(false);
});

it('renders the Live Session Bar with smart free-tier pill and live session metrics', async () => {
  createWorkspaceRecord
    .mockResolvedValueOnce({
      data: {
        data: {
          turn_id: 'turn-1',
          preview_session_id: 'session-1',
          status: 'completed',
          outcome: 'answer',
          reason_code: 'agentic_model_text',
          publication_version: 33,
          reply_text: 'First reply.',
          sources: [],
          trace: {
            provider: 'openai_compatible',
            model: 'deepseek-v4.1-flash:free',
            rounds: 1,
            tool_calls: 2,
            duration_ms: 2000,
            usage: {
              input_tokens: 1000,
              output_tokens: 100,
              cached_input_tokens: 500,
            },
            events: [],
          },
        },
      },
    })
    .mockResolvedValueOnce({
      data: {
        data: {
          turn_id: 'turn-2',
          preview_session_id: 'session-1',
          status: 'completed',
          outcome: 'answer',
          reason_code: 'agentic_model_text',
          publication_version: 33,
          reply_text: 'Second reply.',
          sources: [],
          trace: {
            provider: 'openai_compatible',
            model: 'deepseek-v4.1-flash:free',
            rounds: 2,
            tool_calls: 4,
            duration_ms: 4000,
            usage: {
              input_tokens: 2000,
              output_tokens: 150,
              cached_input_tokens: 1000,
            },
            events: [],
          },
        },
      },
    });

  const view = mountTestChat();
  await flushPromises();

  const bar = view.get('[data-testid="live-session-bar"]');
  expect(bar.get('[data-testid="cost-tier-pill"]').text()).toContain(
    'Free tier (৳0)'
  );
  expect(bar.get('[data-testid="session-metrics"]').text()).toBe(
    'Ready for test messages'
  );
  expect(bar.attributes('title')).toContain('5 requests per minute');

  await submitPreview(view, 'First question');
  await submitPreview(view, 'Second question');

  expect(bar.get('[data-testid="snapshot-pill"]').text()).toContain(
    'Live Snapshot #33'
  );
  expect(bar.get('[data-testid="cost-tier-pill"]').text()).toContain(
    'deepseek-v4.1-flash:free · Free tier (৳0)'
  );
  expect(bar.get('[data-testid="session-metrics"]').text()).toBe(
    '2 turns · Avg 3.0s · 1.5k cached'
  );
});

it('syncs selected turn between chat cards and trace panel and focuses composer on ask-next', async () => {
  createWorkspaceRecord
    .mockResolvedValueOnce({
      data: {
        data: {
          turn_id: 'sync-1',
          preview_session_id: 'session-sync',
          status: 'completed',
          outcome: 'answer',
          reason_code: 'agentic_model_text',
          publication_version: 33,
          reply_text: 'Reply 1',
          sources: [],
          trace: { rounds: 1, tool_calls: 1, duration_ms: 1000, events: [] },
        },
      },
    })
    .mockResolvedValueOnce({
      data: {
        data: {
          turn_id: 'sync-2',
          preview_session_id: 'session-sync',
          status: 'completed',
          outcome: 'answer',
          reason_code: 'agentic_model_text',
          publication_version: 33,
          reply_text: 'Reply 2',
          sources: [],
          trace: { rounds: 2, tool_calls: 3, duration_ms: 2000, events: [] },
        },
      },
    });

  const view = mountTestChat();
  await flushPromises();
  await submitPreview(view, 'One');
  await submitPreview(view, 'Two');

  const panel = view.findComponent({ name: 'TestChatTracePanel' });
  expect(panel.props('turnIndex')).toBe(1);
  expect(panel.props('totalTurns')).toBe(2);

  await view.findAll('[data-testid="chat-turn-card"]')[0].trigger('click');
  expect(panel.props('turnIndex')).toBe(0);
  expect(panel.props('turn').turn_id).toBe('sync-1');

  panel.vm.$emit('select-turn', 1);
  await flushPromises();
  expect(panel.props('turnIndex')).toBe(1);

  const textarea = view.get('#plugent-preview-text').element;
  const focusSpy = vi.spyOn(textarea, 'focus');
  panel.vm.$emit('ask-next');
  await flushPromises();
  expect(focusSpy).toHaveBeenCalledTimes(1);
});
