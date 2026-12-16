___TERMS_OF_SERVICE___

By creating or modifying this file you agree to Google Tag Manager's Community
Template Gallery Developer Terms of Service available at
https://developers.google.com/tag-manager/gallery-tos (or such other URL as
Google may provide), as modified from time to time.


___INFO___

{
  "type": "TAG",
  "id": "cvt_temp_public_id",
  "version": 1,
  "securityGroups": [],
  "displayName": "HotMaps — Session Replay, Heatmaps & Bug Diagnosis",
  "categories": ["ANALYTICS", "HEAT_MAP", "SESSION_RECORDING"],
  "brand": {
    "id": "brand_hotmaps",
    "displayName": "HotMaps",
    "thumbnail": ""
  },
  "description": "Install HotMaps (session replay, heatmaps, rage/dead-click and JS/network error diagnosis) and send events or identify users. Consent-first and masked by default. Free plan: 5 projects, no card. https://hotmaps.doogree.co.il",
  "containerContexts": ["WEB"]
}


___TEMPLATE_PARAMETERS___

[
  {
    "type": "SELECT",
    "name": "tagAction",
    "displayName": "What should this tag do?",
    "selectItems": [
      { "value": "install", "displayValue": "Install HotMaps (fire on All Pages)" },
      { "value": "track", "displayValue": "Send an event (e.g. lead, purchase)" },
      { "value": "identify", "displayValue": "Identify the signed-in user" }
    ],
    "simpleValueType": true,
    "defaultValue": "install"
  },
  {
    "type": "TEXT",
    "name": "siteId",
    "displayName": "Project ID (site_…)",
    "simpleValueType": true,
    "help": "Dashboard → your project → Install. Looks like site_1a2b3c4d5e6f7a8b.",
    "valueValidators": [
      { "type": "NON_EMPTY" },
      { "type": "REGEX", "args": ["^[A-Za-z0-9_-]{6,40}$"] }
    ],
    "enablingConditions": [{ "paramName": "tagAction", "paramValue": "install", "type": "EQUALS" }]
  },
  {
    "type": "TEXT",
    "name": "eventName",
    "displayName": "Event name",
    "simpleValueType": true,
    "help": "Canonical names: view_item, add_to_cart, begin_checkout, purchase, lead, sign_up.",
    "valueValidators": [{ "type": "NON_EMPTY" }],
    "enablingConditions": [{ "paramName": "tagAction", "paramValue": "track", "type": "EQUALS" }]
  },
  {
    "type": "SIMPLE_TABLE",
    "name": "eventProps",
    "displayName": "Event properties (optional)",
    "simpleTableColumns": [
      { "defaultValue": "", "displayName": "Name", "name": "key", "type": "TEXT" },
      { "defaultValue": "", "displayName": "Value", "name": "value", "type": "TEXT" }
    ],
    "enablingConditions": [{ "paramName": "tagAction", "paramValue": "track", "type": "EQUALS" }]
  },
  {
    "type": "TEXT",
    "name": "userId",
    "displayName": "User ID",
    "simpleValueType": true,
    "help": "Your own internal id. Do not send emails or phone numbers.",
    "valueValidators": [{ "type": "NON_EMPTY" }],
    "enablingConditions": [{ "paramName": "tagAction", "paramValue": "identify", "type": "EQUALS" }]
  },
  {
    "type": "SIMPLE_TABLE",
    "name": "userTraits",
    "displayName": "User traits (optional)",
    "simpleTableColumns": [
      { "defaultValue": "", "displayName": "Name", "name": "key", "type": "TEXT" },
      { "defaultValue": "", "displayName": "Value", "name": "value", "type": "TEXT" }
    ],
    "enablingConditions": [{ "paramName": "tagAction", "paramValue": "identify", "type": "EQUALS" }]
  }
]


___SANDBOXED_JS_FOR_WEB_TEMPLATE___

const injectScript = require('injectScript');
const copyFromWindow = require('copyFromWindow');
const callInWindow = require('callInWindow');
const createQueue = require('createQueue');
const encodeUriComponent = require('encodeUriComponent');
const makeTableMap = require('makeTableMap');
const logToConsole = require('logToConsole');

const LOADER = 'https://cdn.hotmaps.doogree.co.il/d.js';

// Calls hotmaps.<method>() if the recorder is up, otherwise queues the call;
// the recorder drains window.__hotmapsQueue when it boots.
const send = (method, args) => {
  if (copyFromWindow('hotmaps.' + method)) {
    callInWindow('hotmaps.' + method, args[0], args[1]);
  } else {
    createQueue('__hotmapsQueue')({ m: method, a: args });
  }
};

const action = data.tagAction || 'install';

if (action === 'install') {
  injectScript(
    LOADER + '?site=' + encodeUriComponent(data.siteId),
    data.gtmOnSuccess,
    data.gtmOnFailure,
    'hotmaps-loader'
  );
} else if (action === 'track') {
  send('track', [data.eventName, data.eventProps ? makeTableMap(data.eventProps, 'key', 'value') : {}]);
  data.gtmOnSuccess();
} else if (action === 'identify') {
  send('identify', [data.userId, data.userTraits ? makeTableMap(data.userTraits, 'key', 'value') : {}]);
  data.gtmOnSuccess();
} else {
  logToConsole('HotMaps: unknown tag action ' + action);
  data.gtmOnFailure();
}


___WEB_PERMISSIONS___

[
  {
    "instance": {
      "key": { "publicId": "inject_script", "versionId": "1" },
      "param": [
        {
          "key": "urls",
          "value": { "type": 2, "listItem": [{ "type": 1, "string": "https://cdn.hotmaps.doogree.co.il/*" }] }
        }
      ]
    },
    "clientAnnotations": { "isEditedByUser": true },
    "isRequired": true
  },
  {
    "instance": {
      "key": { "publicId": "access_globals", "versionId": "1" },
      "param": [
        {
          "key": "keys",
          "value": {
            "type": 2,
            "listItem": [
              {
                "type": 3,
                "mapKey": [
                  { "type": 1, "string": "key" },
                  { "type": 1, "string": "read" },
                  { "type": 1, "string": "write" },
                  { "type": 1, "string": "execute" }
                ],
                "mapValue": [
                  { "type": 1, "string": "hotmaps.track" },
                  { "type": 8, "boolean": true },
                  { "type": 8, "boolean": false },
                  { "type": 8, "boolean": true }
                ]
              },
              {
                "type": 3,
                "mapKey": [
                  { "type": 1, "string": "key" },
                  { "type": 1, "string": "read" },
                  { "type": 1, "string": "write" },
                  { "type": 1, "string": "execute" }
                ],
                "mapValue": [
                  { "type": 1, "string": "hotmaps.identify" },
                  { "type": 8, "boolean": true },
                  { "type": 8, "boolean": false },
                  { "type": 8, "boolean": true }
                ]
              },
              {
                "type": 3,
                "mapKey": [
                  { "type": 1, "string": "key" },
                  { "type": 1, "string": "read" },
                  { "type": 1, "string": "write" },
                  { "type": 1, "string": "execute" }
                ],
                "mapValue": [
                  { "type": 1, "string": "__hotmapsQueue" },
                  { "type": 8, "boolean": true },
                  { "type": 8, "boolean": true },
                  { "type": 8, "boolean": false }
                ]
              }
            ]
          }
        }
      ]
    },
    "clientAnnotations": { "isEditedByUser": true },
    "isRequired": true
  },
  {
    "instance": {
      "key": { "publicId": "logging", "versionId": "1" },
      "param": [{ "key": "environments", "value": { "type": 1, "string": "debug" } }]
    },
    "isRequired": true
  }
]


___TESTS___

scenarios:
- name: install injects the loader with the site id
  code: |-
    const mockData = { tagAction: 'install', siteId: 'site_1a2b3c4d5e6f7a8b' };
    mock('injectScript', (url, onSuccess) => {
      assertThat(url).isEqualTo('https://cdn.hotmaps.doogree.co.il/d.js?site=site_1a2b3c4d5e6f7a8b');
      onSuccess();
    });
    runCode(mockData);
    assertApi('gtmOnSuccess').wasCalled();
- name: track queues when the recorder is not loaded yet
  code: |-
    const mockData = { tagAction: 'track', eventName: 'lead', eventProps: [{ key: 'form', value: 'contact' }] };
    mock('copyFromWindow', () => undefined);
    let queued;
    mock('createQueue', () => (item) => { queued = item; });
    runCode(mockData);
    assertThat(queued.m).isEqualTo('track');
    assertThat(queued.a[0]).isEqualTo('lead');
    assertThat(queued.a[1].form).isEqualTo('contact');
    assertApi('gtmOnSuccess').wasCalled();


___NOTES___

HotMaps GTM template. Source of truth: github.com/idanperiyoel/hotmaps-sdk (integrations/gtm-template).
