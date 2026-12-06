// Configuración de Firebase
// IMPORTANTE: Reemplaza estos valores con los de tu proyecto de Firebase
// 1. Ve a https://console.firebase.google.com/
// 2. Crea un nuevo proyecto
// 3. Añade una app web
// 4. Copia la configuración (firebaseConfig) y pégala aquí

const firebaseConfig = {
  apiKey: "AIzaSyCcNHY3IkriyV1lUejtL3qDn8luklhRo3o",
  authDomain: "web-vgm.firebaseapp.com",
  projectId: "web-vgm",
  storageBucket: "web-vgm.firebasestorage.app",
  messagingSenderId: "1092815793613",
  appId: "1:1092815793613:web:e9cb4a3d669bede8696884"
};

// Inicializar Firebase (se cargará desde los scripts en el HTML)
// Las librerías de Firebase se cargarán vía CDN en los archivos HTML

// Oposición de esta web. Decide dónde se guardan los datos de cada usuario en
// Firestore (el mismo proyecto lo comparten la app y las webs de TCEE y DCE):
// TCEE, en la raíz users/{uid}; cualquier otra, en users/{uid}/oposiciones/{id}.
// La web de DCE pone aquí 'dce'.
const OPOSICION_WEB = 'tcee';

// Documento raíz de los datos del usuario en la oposición de esta web.
function docUsuario(db, uid) {
  const usuario = db.collection('users').doc(uid);
  return OPOSICION_WEB === 'tcee' ? usuario : usuario.collection('oposiciones').doc(OPOSICION_WEB);
}

// App Check en modo «solo medir» (6/12/2026): Firebase cuenta qué peticiones a Firestore vienen
// de esta web (reCAPTCHA Enterprise); ningún servicio lo exige todavía. Solo con la sesión iniciada
// (Firestore solo se usa entonces): así reCAPTCHA no evalúa a cada visitante, que tiene coste.
// auth.js lo llama al saber que hay sesión; la marca tcee_sesion lo adelanta al cargar la página.
const FIREBASE_SDK = '10.14.1';
const CLAVE_RECAPTCHA_APPCHECK = '6Lfc60AuAAAAAI4VFUScQaHKxqpuHfiuRcKJ-l79';
let appCheckActivado = false;
function activarAppCheck() {
  if (appCheckActivado || typeof firebase === 'undefined' || !firebase.apps.length) return;
  appCheckActivado = true;
  const activar = () => {
    try {
      firebase.appCheck().activate(new firebase.appCheck.ReCaptchaEnterpriseProvider(CLAVE_RECAPTCHA_APPCHECK), true);
    } catch (e) {
      console.warn('App Check:', e);
    }
  };
  if (firebase.appCheck) { activar(); return; }
  const s = document.createElement('script');
  s.src = 'https://www.gstatic.com/firebasejs/' + FIREBASE_SDK + '/firebase-app-check-compat.js';
  s.onload = activar;
  document.head.appendChild(s);
}
