// Route keys are also the permanent public URLs and the source paths for individual articles.
export const pages = {
  '/': {
    title: 'Hive — Interactive vector animation editor for Mac',
    description: 'Animate vector art with keyframes and state machines on Mac. Try editable examples, compare export formats and play Hive animations in SwiftUI or on the web.',
    image: 'Editor',
  },
  '/benchmarks': {
    title: 'Hive animation benchmarks across Chrome, Firefox and WebKit',
    description: 'Compare Hive’s browser CPU use and playback clocks across three engines, explore the Rive comparison and try 1,000 synchronized characters on one canvas.',
    image: 'Pip',
  },
  '/benchmarks/expanded': {
    title: 'Hive and Rive web performance tests — Interactive results',
    description: 'Explore playback, CPU use, file sizes and memory in Hive and Rive. Compare seven web animation loaders and download the trial data and methods.',
    image: 'Chase',
  },
  '/docs': {
    title: 'Hive Docs — Vector animation guides for Mac',
    description: 'Learn Hive with seven hands-on guides. Start with a sample project, animate keyframes, add click interactions, recover files and export to the web.',
    image: 'Editor',
  },
  '/docs/start': {
    title: 'Install Hive and open your first animation on Mac',
    description: 'Check Mac requirements, install the Hive preview and open Orbit Buddy. Play the timeline, test a wave and save your own editable animation.',
    image: 'Editor',
  },
  '/docs/keyframes': {
    title: 'Animate a bouncing ball with keyframes in Hive',
    description: 'Create a looping bounce in Hive with three keyframes. Change the timing, adjust easing and step through the frames to refine the landing.',
    image: 'Editor',
  },
  '/docs/interactions': {
    title: 'Build click and hover interactions in Hive',
    description: 'Use Pip the red panda to trace a click from a listener to a trigger. Test state transitions in Hive and find out why a character might stay still.',
    image: 'StateMachine',
  },
  '/docs/files': {
    title: 'Save, compress and recover Hive animation projects',
    description: 'Keep an editable .hive master, share a compact .hivepack and find recovery drafts on macOS. Compare two versions of the same downloadable project.',
    image: 'Editor',
  },
  '/docs/export': {
    title: 'Export Hive animations for apps, video and the web',
    description: 'Choose between interactive HTML, JavaScript, GIF, MP4, SVG and PNG exports. Learn which formats keep interactions and how to preserve an editable master.',
    image: 'Chase',
  },
  '/docs/web': {
    title: 'Embed a Hive animation with HTML and JavaScript',
    description: 'Mount an exported Hive character on a web page, connect its Jump trigger to a button, troubleshoot a blank player and clean up on unmount.',
    image: 'Pip',
  },
  '/docs/troubleshooting': {
    title: 'Troubleshoot Hive installation, playback and exports',
    description: 'Check your Mac preview download, diagnose an empty canvas or a missed tap and recover missing edits. Test with a known Hive project before changing yours.',
    image: 'Editor',
  },
  '/blog': {
    title: 'Hive Blog — Animation timing, interactions and file formats',
    description: 'Study a chase frame by frame, experiment with a red panda’s triggers and see how HivePack compresses an editable animation. Each article includes a project.',
    image: 'Chase',
  },
  '/blog/timing': {
    title: 'Animation timing — How to land a joke in 17 frames | Hive',
    description: 'Pause Midnight Sprint at five key poses to see how a glance, a shadow and a slowing camera set up a stumble. Try editing the chase yourself in Hive.',
    image: 'Chase',
  },
  '/blog/pip': {
    title: 'Triggers vs. Booleans in an animation state machine | Hive',
    description: 'Click Jump and toggle Hover to see how Pip chooses a landing pose. Explore one-shot triggers and persistent Boolean inputs in a working Hive state machine.',
    image: 'Pip',
  },
  '/blog/packing': {
    title: 'How HivePack compresses a 78,194-byte animation | Hive',
    description: 'Compare editable JSON and HivePack files for three scenes. Follow Pip from 78,194 to 7,681 bytes and measure the separate cost of a browser player.',
    image: 'Pip',
  },
}

export const imageDescriptions = {
  Editor: 'Orbit Buddy and its animation timeline in the Hive Mac editor',
  StateMachine: 'Transitions between Orbit Buddy’s poses in the Hive state machine editor',
  Pip: 'Pip, the animated red panda with a striped tail',
  Chase: 'Nia races past a haunted house with Moss in pursuit in Midnight Sprint',
}
