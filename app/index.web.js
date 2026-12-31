import { registerRootComponent } from 'expo';
import { LoadSkiaWeb } from '@shopify/react-native-skia/lib/module/web';
// Skia has to finish loading before any module that uses it is evaluated.
LoadSkiaWeb({ locateFile: (f) => '/' + f }).then(() => registerRootComponent(require('./src/App').default));
