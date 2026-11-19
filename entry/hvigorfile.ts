import { copyFileSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { getNode, hvigor } from '@ohos/hvigor';
import { hapTasks } from '@ohos/hvigor-ohos-plugin';

const node = getNode(__filename);
hvigor.nodesEvaluated(() => node.registerTask({
  name: 'default@PreserveLauncherIcon',
  dependencies: ['default@CompileResource'],
  postDependencies: ['default@PackageHap'],
  run() {
    // DevEco 26 resizes the launcher PNGs to 512px, while release checks require 1024px layers.
    const entry = node.getNodePath();
    const source = join(entry, '../AppScope/resources/base/media');
    const compiled = join(entry, 'build/default/intermediates/res/default/resources/base/media');
    for (const name of ['foreground.png', 'background.png']) {
      const original = join(source, name);
      const target = join(compiled, name);
      if (!readFileSync(original).equals(readFileSync(target))) copyFileSync(original, target);
    }
  }
}));

export default {
  system: hapTasks,
  plugins: []
};
