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
  wrapper = shallowMount(TestChat);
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
            photo_enabled: true,
            photo_attempts: 0,
            photo_limit: 100,
            model_reserved_micro_bdt: 0,
            model_limit_micro_bdt: 5000000,
            preview_turns_per_minute: 5,
          },
        },
      });
    }
    if (path === 'test_chat/turns') {
      return Promise.resolve({ data: { data: [] } });
    }
    return Promise.resolve({ data: { data: {} } });
  });
});

it('reloads an accepted fictional turn from durable Owner history after mounting', async () => {
  getWorkspace.mockImplementation((_shop, path) => {
    if (path === 'test_chat/turns') {
      return Promise.resolve({
        data: {
          data: [
            {
              turn_id: 'accepted-1',
              status: 'completed',
              message: 'AB-1 কত?',
              reply_text: 'AB-1 এর দাম ৫০০ টাকা।',
              sources: [],
            },
          ],
        },
      });
    }
    if (path === 'settings')
      return Promise.resolve({
        data: { data: { revision: 4, assistant_enabled: true } },
      });
    return Promise.resolve({ data: { data: {} } });
  });
  const view = mountTestChat();
  await flushPromises();
  expect(view.text()).toContain('AB-1 কত?');
  expect(view.text()).toContain('AB-1 এর দাম ৫০০ টাকা।');
});

it('keeps a new accepted reply when an older history request arrives late', async () => {
  const original = getWorkspace.getMockImplementation();
  let finishHistory;
  getWorkspace.mockImplementation((shop, path, ...args) => {
    if (path === 'test_chat/turns')
      return new Promise(resolve => {
        finishHistory = resolve;
      });
    return original(shop, path, ...args);
  });
  createWorkspaceRecord.mockResolvedValueOnce({
    data: {
      data: {
        turn_id: 'fresh',
        status: 'completed',
        outcome: 'answer',
        reply_text: 'Fresh reply',
        sources: [],
      },
    },
  });
  const view = mountTestChat();
  await flushPromises();
  await view.get('#plugent-preview-text').setValue('New question');
  await view.get('form').trigger('submit');
  await flushPromises();
  finishHistory({
    data: {
      data: [
        {
          turn_id: 'old',
          status: 'completed',
          message: 'Old question',
          reply_text: 'Old reply',
          sources: [],
        },
      ],
    },
  });
  await flushPromises();
  expect(view.text()).toContain('Fresh reply');
  expect(view.text()).toContain('Old reply');
});

it('does not restore a historical handoff as a resumable active session', async () => {
  const original = getWorkspace.getMockImplementation();
  getWorkspace.mockImplementation((shop, path, ...args) => {
    if (path === 'test_chat/turns')
      return Promise.resolve({
        data: {
          data: [
            {
              turn_id: 'old-handoff',
              outcome: 'would_handoff',
              reply_text: 'Historical handoff',
              handoff: {},
              sources: [],
            },
          ],
        },
      });
    return original(shop, path, ...args);
  });
  const view = mountTestChat();
  await flushPromises();
  expect(view.text()).toContain('Historical handoff');
  expect(
    view
      .findAllComponents({ name: 'Button' })
      .some(button => button.props('label') === 'Resume assistant')
  ).toBe(false);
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

it('renders safe fallback notice on provider failure without leaking internals', async () => {
  createWorkspaceRecord.mockResolvedValueOnce({
    data: {
      data: {
        turn_id: '22222222-2222-2222-2222-222222222222',
        preview_session_id: 'signed-session-token',
        status: 'completed',
        outcome: 'safe_fallback',
        reason_code: 'provider_quota',
        reply_text: 'I can’t check that right now. Please try again shortly.',
        sources: [],
        trace: {
          provider: 'groq',
          model: 'openai/gpt-oss-20b',
          rounds: 1,
          tool_calls: 0,
          duration_ms: 150,
          events: [],
        },
      },
    },
  });

  const view = mountTestChat();
  await flushPromises();

  await view.get('#plugent-preview-text').setValue('Hello');
  await view.get('form').trigger('submit');
  await flushPromises();

  expect(view.text()).toContain(
    'I can’t check that right now. Please try again shortly.'
  );
  expect(view.text()).not.toContain('shop owner');
  expect(view.text()).toContain('Safe fallback used (provider_quota).');
});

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

it('hides the photo input when matching is disabled', async () => {
  getWorkspace.mockResolvedValue({
    data: {
      data: { revision: 4, assistant_enabled: true, photo_enabled: false },
    },
  });
  const view = mountTestChat();
  await flushPromises();
  expect(view.find('input[type="file"]').exists()).toBe(false);
  expect(view.get('form').exists()).toBe(true);
});

it('cancels a paused photo on unmount without uploading it again', async () => {
  createWorkspaceRecord.mockRejectedValueOnce(new Error('offline'));
  const view = mountTestChat();
  await flushPromises();
  const input = view.get('input[type="file"]');
  Object.defineProperty(input.element, 'files', {
    value: [new File(['sample'], 'sample.png')],
  });
  await input.trigger('change');
  await view.get('form').trigger('submit');
  await flushPromises();
  const form = createWorkspaceRecord.mock.calls[0][2];
  expect(form.get('photo').name).toBe('sample.png');
  view.unmount();
  wrapper = null;
  expect(deleteWorkspaceRecord).toHaveBeenCalledWith(
    1,
    `test_chat/turns/${form.get('request_id')}`
  );
  expect(createWorkspaceRecord).toHaveBeenCalledTimes(1);
});

it.each([
  ['PhotoMatchCard', 'card', { cards: [{ id: 71, name: 'Sample' }] }],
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
  const tabTwo = shallowMount(TestChat);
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
