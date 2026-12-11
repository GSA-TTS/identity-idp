import { render } from 'react-dom';
import { useInstanceId } from '@18f/identity-react-hooks';
import { ChangeEvent, useState, useEffect } from 'react';

const { currentScript } = document;

function loadSessionId(): string | undefined {
  if (currentScript instanceof HTMLScriptElement) {
    return new URL(currentScript.src).searchParams.get('session_id') || undefined;
  }
}

function submitMockFraudResult({ result, sessionId }: { result: string; sessionId?: string }) {
  fetch('/test/device_profiling', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      session_id: sessionId,
      result,
    }),
  });
}

interface ChaosOption {
  apply: () => void;
  undo: () => void;
}

const CHAOS_OPTIONS: ChaosOption[] = [
  {
    apply: () => {
      document.body.style.transform = 'scale(-1, 1)';
    },
    undo: () => {
      document.body.style.transform = '';
    },
  },
  {
    apply: () => {
      document.body.style.transform = 'rotate(5deg)';
    },
    undo: () => {
      document.body.style.transform = '';
    },
  },
  {
    apply: () => {
      document.body.style.filter = 'invert(100%)';
    },
    undo: () => {
      document.body.style.filter = '';
    },
  },
  {
    apply: () => {
      document.body.style.fontFamily = 'Comic Sans MS';
    },
    undo: () => {
      document.body.style.fontFamily = '';
    },
  },
];

function MockDeviceProfilingOptions({
  refreshedLayout,
  sandboxNotes,
}: {
  refreshedLayout: boolean;
  sandboxNotes: string[];
}) {
  const [selectedValue, setSelectedValue] = useState('pass');

  useEffect(() => {
    if (selectedValue === 'chaotic') {
      const randomChaosOption = CHAOS_OPTIONS[Math.floor(Math.random() * CHAOS_OPTIONS.length)];
      randomChaosOption.apply();
      return randomChaosOption.undo;
    }
    if (selectedValue) {
      submitMockFraudResult({ result: selectedValue, sessionId: loadSessionId() });
    }
  }, [selectedValue]);

  const instanceId = useInstanceId();
  const inputId = `select-input-${instanceId}`;
  const headingId = `sandbox-testing-heading-${instanceId}`;

  const options = [
    { value: 'pass', title: 'Pass' },
    { value: 'reject', title: 'Reject' },
    { value: 'review', title: 'Review' },
    { value: 'no_result', title: 'No Result' },
    { value: 'chaotic', title: 'Do something chaotic' },
  ];

  const select = (
    <select
      className={refreshedLayout ? 'usa-select' : 'border-05 border-accent-warm-dark'}
      onChange={(event: ChangeEvent<HTMLSelectElement>) => {
        const targetValue = event.target.value;
        setSelectedValue(targetValue);
      }}
      name="mock_profiling_result"
      id={inputId}
      defaultValue={selectedValue}
    >
      {options.map(({ value, title }) => (
        <option value={value} key={value}>
          {title}
        </option>
      ))}
    </select>
  );

  if (refreshedLayout) {
    return (
      <div className="usa-alert usa-alert--warning" role="region" aria-labelledby={headingId}>
        <div className="usa-alert__body">
          <p className="usa-alert__heading" id={headingId}>
            For sandbox testing only
          </p>
          <div className="usa-alert__text">
            {sandboxNotes.map((note) => (
              <p key={note}>{note}</p>
            ))}
            <div>
              <label className="usa-label" htmlFor={inputId}>
                Mock device profiling result
              </label>
              {select}
            </div>
          </div>
        </div>
      </div>
    );
  }

  return (
    <>
      <label className="usa-label" htmlFor={inputId}>
        <strong className="text-accent-warm-dark">For sandbox testing only:</strong> Mock device
        profiling behavior
      </label>
      {select}
    </>
  );
}

const appRoot = document.createElement('div');
const refreshedMain = document.querySelector('.auth-page__main');
if (refreshedMain) {
  refreshedMain.append(appRoot);
} else {
  currentScript?.after(appRoot);
}
const sandboxNotes = Array.from(
  document.querySelectorAll<HTMLElement>('[data-sandbox-testing-note]'),
  (element) => element.dataset.sandboxTestingNote || '',
).filter(Boolean);
render(
  <MockDeviceProfilingOptions refreshedLayout={!!refreshedMain} sandboxNotes={sandboxNotes} />,
  appRoot,
);
