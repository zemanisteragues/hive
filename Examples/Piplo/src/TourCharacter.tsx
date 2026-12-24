import mountCafe from './hive/Cafe.js'
import mountPip from './hive/Pip.js'
import mountTravel from './hive/Travel.js'
import mountTrophy from './hive/Trophy.js'
import { useCharacter } from './useCharacter'

const characters = {
  Pip: { mount: mountPip, label: 'Greet Pip' },
  Cafe: { mount: mountCafe, label: 'Tap the coffee cup' },
  Travel: { mount: mountTravel, label: 'Make the plane swoop' },
  Trophy: { mount: mountTrophy, label: 'Celebrate with the trophy' },
}

export function TourCharacter({ asset, running }: { asset: keyof typeof characters, running: boolean }) {
  const { mount, label } = characters[asset]
  const { host, player } = useCharacter(mount, running)
  const panda = asset === 'Pip'
  return <button className="tour-character" data-hive={asset} aria-label={label}
    disabled={!running}
    onClick={() => player.current?.fire(panda ? 'Jump' : 'Tap')}
    onPointerEnter={event => {
      if (panda && event.pointerType !== 'touch') player.current?.set('Hover', 1)
    }}
    onPointerLeave={() => { if (panda) player.current?.set('Hover', 0) }}>
    <span className="stage" ref={host} aria-hidden="true" />
  </button>
}
