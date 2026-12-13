import { flushPromises, shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import TestChat from './TestChat.vue';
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
            photo_attempts: 0,
            photo_limit: 100,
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
  expect(trace.text()).toContain('items=1');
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
        reply_text: 'Sorry, I cannot confirm that right now.',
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

  expect(view.text()).toContain('Sorry, I cannot confirm that right now.');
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
