// Le même opérateur avec controller-runtime, la bibliothèque de kubebuilder et d'Operator SDK.
// Observation, file de travail, délais exponentiels et élection sont fournis : il reste Reconcile.
package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"slices"

	appsv1 "k8s.io/api/apps/v1"
	corev1 "k8s.io/api/core/v1"
	"k8s.io/apimachinery/pkg/api/meta"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/apimachinery/pkg/runtime/schema"
	"k8s.io/apimachinery/pkg/util/intstr"
	appsac "k8s.io/client-go/applyconfigurations/apps/v1"
	coreac "k8s.io/client-go/applyconfigurations/core/v1"
	metaac "k8s.io/client-go/applyconfigurations/meta/v1"
	clientgoscheme "k8s.io/client-go/kubernetes/scheme"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/controller/controllerutil"
	"sigs.k8s.io/controller-runtime/pkg/log/zap"
	metricsserver "sigs.k8s.io/controller-runtime/pkg/metrics/server"
)

const (
	nomOperateur = "operateur-sites"
	finaliseur   = "lab-72.kav.example/annuaire"
	espace       = "lab-72-operateur"
)

// ---- L'API. Dans un vrai projet, controller-gen produit la CRD et DeepCopy depuis ces types.

type SiteSpec struct {
	Domaine  string `json:"domaine"`
	Page     string `json:"page"`
	Replicas int32  `json:"replicas"`
}

type SiteStatus struct {
	ObservedGeneration int64              `json:"observedGeneration,omitempty"`
	Replicas           int32              `json:"replicas"`
	Conditions         []metav1.Condition `json:"conditions,omitempty"`
}

type Site struct {
	metav1.TypeMeta   `json:",inline"`
	metav1.ObjectMeta `json:"metadata"`
	Spec              SiteSpec   `json:"spec"`
	Status            SiteStatus `json:"status"`
}

type SiteList struct {
	metav1.TypeMeta `json:",inline"`
	metav1.ListMeta `json:"metadata"`
	Items           []Site `json:"items"`
}

func (s *Site) DeepCopy() *Site {
	c := *s
	s.ObjectMeta.DeepCopyInto(&c.ObjectMeta)
	c.Status.Conditions = slices.Clone(s.Status.Conditions)
	return &c
}
func (s *Site) DeepCopyObject() runtime.Object { return s.DeepCopy() }
func (l *SiteList) DeepCopyObject() runtime.Object {
	c := *l
	c.Items = make([]Site, len(l.Items))
	for i := range l.Items {
		c.Items[i] = *l.Items[i].DeepCopy()
	}
	return &c
}

// ---- La réconciliation

type Reconciler struct{ client.Client }

func (r *Reconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
	var site Site
	if err := r.Get(ctx, req.NamespacedName, &site); err != nil { // lu dans le cache, pas dans l'API
		return ctrl.Result{}, client.IgnoreNotFound(err)
	}

	if !site.DeletionTimestamp.IsZero() {
		if controllerutil.ContainsFinalizer(&site, finaliseur) {
			if err := r.annuaire(ctx, site.Spec.Domaine, nil); err != nil {
				return ctrl.Result{}, err // le finaliseur reste : on réessaiera
			}
			avant := site.DeepCopy()
			controllerutil.RemoveFinalizer(&site, finaliseur)
			return ctrl.Result{}, client.IgnoreNotFound(r.Patch(ctx, &site, client.MergeFromWithOptions(avant, client.MergeFromWithOptimisticLock{})))
		}
		return ctrl.Result{}, nil
	}
	if avant := site.DeepCopy(); controllerutil.AddFinalizer(&site, finaliseur) {
		if err := r.Patch(ctx, &site, client.MergeFromWithOptions(avant, client.MergeFromWithOptimisticLock{})); err != nil {
			return ctrl.Result{}, err
		}
	}
	cible := site.Name + "." + site.Namespace
	if err := r.annuaire(ctx, site.Spec.Domaine, &cible); err != nil {
		return ctrl.Result{}, err
	}

	for _, enfant := range enfants(&site) {
		err := r.Apply(ctx, enfant, client.FieldOwner(nomOperateur), client.ForceOwnership)
		if err != nil {
			return ctrl.Result{}, err
		}
	}

	var d appsv1.Deployment
	if err := r.Get(ctx, req.NamespacedName, &d); err != nil {
		return ctrl.Result{}, client.IgnoreNotFound(err) // cache en retard : un événement viendra
	}
	avant := site.DeepCopy()
	pret := metav1.Condition{
		Type: "Ready", Status: metav1.ConditionFalse, Reason: "EnCours",
		ObservedGeneration: site.Generation,
	}
	prets := d.Status.ReadyReplicas
	pret.Message = fmt.Sprintf("%d pod(s) prêt(s) sur %d", prets, site.Spec.Replicas)
	if prets >= site.Spec.Replicas {
		pret.Status, pret.Reason = metav1.ConditionTrue, "Complet"
	}
	meta.SetStatusCondition(&site.Status.Conditions, pret) // garde la date si rien ne change
	site.Status.ObservedGeneration = site.Generation
	site.Status.Replicas = prets
	return ctrl.Result{}, r.Status().Patch(ctx, &site, client.MergeFrom(avant))
}

// annuaire inscrit un domaine dans le système extérieur, ou l'en retire si cible est nil.
func (r *Reconciler) annuaire(ctx context.Context, domaine string, cible *string) error {
	corps, err := json.Marshal(map[string]any{"data": map[string]*string{domaine: cible}})
	if err != nil {
		return err
	}
	cm := &corev1.ConfigMap{ObjectMeta: metav1.ObjectMeta{Name: "annuaire", Namespace: espace}}
	return r.Patch(ctx, cm, client.RawPatch("application/merge-patch+json", corps))
}

func enfants(s *Site) []runtime.ApplyConfiguration {
	labels := map[string]string{"app": s.Name, "app.kubernetes.io/managed-by": nomOperateur}
	parent := metaac.OwnerReference().WithAPIVersion("lab-72.kav.example/v1").WithKind("Site").
		WithName(s.Name).WithUID(s.UID).WithController(true).WithBlockOwnerDeletion(true)
	selecteur := map[string]string{"app": s.Name}
	conteneur := coreac.Container().WithName("web").WithImage("busybox:1.38.0").
		WithCommand("httpd", "-f", "-p", "8080", "-h", "/www").
		WithReadinessProbe(coreac.Probe().WithPeriodSeconds(1).WithHTTPGet(coreac.HTTPGetAction().WithPort(intstr.FromInt32(8080)))).
		WithVolumeMounts(coreac.VolumeMount().WithName("page").WithMountPath("/www"))
	return []runtime.ApplyConfiguration{
		coreac.ConfigMap(s.Name, s.Namespace).WithLabels(labels).WithOwnerReferences(parent).
			WithData(map[string]string{"index.html": s.Spec.Page + "\n"}),
		coreac.Service(s.Name, s.Namespace).WithLabels(labels).WithOwnerReferences(parent).
			WithSpec(coreac.ServiceSpec().WithSelector(selecteur).
				WithPorts(coreac.ServicePort().WithPort(80).WithTargetPort(intstr.FromInt32(8080)))),
		appsac.Deployment(s.Name, s.Namespace).WithLabels(labels).WithOwnerReferences(parent).
			WithSpec(appsac.DeploymentSpec().WithReplicas(s.Spec.Replicas).
				WithSelector(metaac.LabelSelector().WithMatchLabels(selecteur)).
				WithTemplate(coreac.PodTemplateSpec().WithLabels(selecteur).
					WithSpec(coreac.PodSpec().WithTerminationGracePeriodSeconds(0).WithContainers(conteneur).
						WithVolumes(coreac.Volume().WithName("page").
							WithConfigMap(coreac.ConfigMapVolumeSource().WithName(s.Name)))))),
	}
}

func main() {
	ctrl.SetLogger(zap.New())
	journal := ctrl.Log.WithName("main")
	schemaConnu := runtime.NewScheme()
	gv := schema.GroupVersion{Group: "lab-72.kav.example", Version: "v1"}
	schemaConnu.AddKnownTypes(gv, &Site{}, &SiteList{})
	metav1.AddToGroupVersion(schemaConnu, gv)
	if err := clientgoscheme.AddToScheme(schemaConnu); err != nil {
		journal.Error(err, "schéma")
		os.Exit(1)
	}
	mgr, err := ctrl.NewManager(ctrl.GetConfigOrDie(), ctrl.Options{
		Scheme:                        schemaConnu,
		Metrics:                       metricsserver.Options{BindAddress: "0"}, // en production : ":8443", avec authentification
		LeaderElection:                true,
		LeaderElectionID:              nomOperateur,
		LeaderElectionNamespace:       espace,
		LeaderElectionReleaseOnCancel: true, // sûr ici : le processus s'arrête juste après Start
	})
	if err == nil {
		err = ctrl.NewControllerManagedBy(mgr).For(&Site{}).
			Owns(&appsv1.Deployment{}).Owns(&corev1.Service{}).Owns(&corev1.ConfigMap{}).
			Complete(&Reconciler{mgr.GetClient()})
	}
	if err == nil {
		err = mgr.Start(ctrl.SetupSignalHandler())
	}
	if err != nil {
		journal.Error(err, "arrêt")
		os.Exit(1)
	}
}
