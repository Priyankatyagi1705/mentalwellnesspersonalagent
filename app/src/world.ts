import { makeMutable, SharedValue } from 'react-native-reanimated';
/** The one living world behind every stage. Stages animate these; Sky and Companion only read them. */
export interface World {
  /** Hour of day, 15 (3 PM) to 27 (3 AM next day). 17.05 is sunset. Drives sun, moon, sky colour. */
  hour: SharedValue<number>;
  /** 0 clear, 1 the hard hour: heavy cloud rolled in, distant soft lightning. */
  storm: SharedValue<number>;
  /** 0 to 1. The plan parts the storm: an opening with light pouring through, centred on x=50%, y=38%. */
  part: SharedValue<number>;
  /** 0 to 1 live microphone level. Rings ripple out from the voice point. */
  voice: SharedValue<number>;
  /** 0 to 1, a spoken note lifting from the voice point and settling as a star at STARS[3]. */
  lift: SharedValue<number>;
  /** 0 to 4 (fractional): how many of the four Sunday stars are lit. */
  stars: SharedValue<number>;
  /** 0 to 1: the line drawing itself through the four stars, then glowing. */
  link: SharedValue<number>;
  /** 0 to 1 aurora ribbon: the agent is thinking / planning. */
  aurora: SharedValue<number>;
  /** 0 to 12 (fractional): gold stars lit, one per good evening kept. GOLD points in order; from 12, faint lines join them into a dog. */
  gold: SharedValue<number>;
  /** Height of the dune Companion stands on, as a fraction of screen height (GROUND by default). Stages raise it so controls sit on dark ground. */
  ground: SharedValue<number>;
  /** Pixels of parallax from tilt or drag, about -20 to 20. */
  tiltX: SharedValue<number>;
  tiltY: SharedValue<number>;
}
export const world: World = {
  hour: makeMutable(17), storm: makeMutable(0), part: makeMutable(0), voice: makeMutable(0), lift: makeMutable(0),
  stars: makeMutable(0), link: makeMutable(0), aurora: makeMutable(0), gold: makeMutable(0), ground: makeMutable(0.86), tiltX: makeMutable(0), tiltY: makeMutable(0),
};
/** Four Sunday stars, as fractions of screen width and height, oldest first. */
export const STARS: [number, number][] = [[0.17, 0.42], [0.39, 0.3], [0.62, 0.39], [0.83, 0.27]];
/** Where the voice comes from (the hold button), as fractions. */
export const VOICE_AT: [number, number] = [0.5, 0.8];
/** The default ground line Companion stands on, as a fraction of screen height. */
export const GROUND = 0.86;
/** Companion as a constellation: a round light with a flame tip (0 to 6), two eyes (7, 8) and a smile (9, 10, 11). Fractions of screen width and height. */
export const GOLD: [number, number][] = [[0.570, 0.262],[0.723, 0.385],[0.758, 0.493],[0.636, 0.565],[0.361, 0.565],[0.239, 0.493],[0.316, 0.364],[0.407, 0.441],[0.590, 0.441],[0.397, 0.491],[0.601, 0.491],[0.499, 0.521]];
export const GOLD_LINES: [number, number][] = [[0,1],[1,2],[2,3],[3,4],[4,5],[5,6],[6,0],[9,11],[11,10]];
